"""Local desktop demo. Serve the interface and share the existing menu API."""

import argparse
import hashlib
from functools import lru_cache
from http import HTTPStatus
import json
import mimetypes
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.parse import unquote, urlsplit
import webbrowser

PROJECT = Path(__file__).resolve().parent.parent
FRONTEND = PROJECT / 'frontend'
WEB_RUNTIME = PROJECT / 'web'
sys.path.insert(0, str(PROJECT))
from backend.demo_server import Handler, MenuServer, ServiceError
from backend.recipe_art import art_path, check_updated_menu, merged_asset, refresh_index
from backend.recipe_search import recommend_from_catalog
from database.workspace import prepare_database, read_workspace, write_workspace

ASSETS = PROJECT / 'mobile' / 'assets'
RECIPE_ART = WEB_RUNTIME / 'recipe_art'
ART_MANIFEST = RECIPE_ART / 'manifest.json'
RECIPE_INDEX = WEB_RUNTIME / 'build' / 'recommendation-catalog.json'
UUID = re.compile(r'[a-f0-9-]{36}')
STATIC = {
    '/': FRONTEND / 'index.html',
    '/style.css': FRONTEND / 'style.css',
    '/app.js': FRONTEND / 'app.js',
    '/assistant.js': FRONTEND / 'assistant.js',
    '/three.min.js': FRONTEND / 'three.min.js',
    '/sunlit-bg.jpg': FRONTEND / 'sunlit-bg.jpg',
    '/sunlit-cover.jpg': FRONTEND / 'sunlit-cover.jpg',
    '/wechef-logo.png': FRONTEND / 'wechef-logo.png',
    '/kitchen-scene.js': FRONTEND / 'kitchen_scene.js',
    '/planner.js': WEB_RUNTIME / 'build' / 'planner.js',
}


@lru_cache(maxsize=2)
def _validated_catalog(source, snapshot, modified):
    # Only use the prebuilt timing overlay for the exact illustrated revision.
    data = snapshot.read_bytes()
    if json.loads(data).get("timingSource") == hashlib.sha256(source).hexdigest():
        return data
    return source


def published_catalog():
    original = merged_asset(ASSETS / "recipe_library.json", ART_MANIFEST)
    snapshot = ASSETS / "desktop" / "recipe_library.json"
    if original is None or not snapshot.is_file():
        return original
    return _validated_catalog(original, snapshot, snapshot.stat().st_mtime_ns)


class DesktopHandler(Handler):
    def _local_request(self):
        host = self.headers.get('Host', '')
        if host not in {f'127.0.0.1:{self.server.server_port}',
                        f'localhost:{self.server.server_port}'}:
            self.send_json(HTTPStatus.FORBIDDEN, {'error': '请在本机打开演示地址。'})
            return False
        origin = self.headers.get('Origin')
        if origin and origin != f'http://{host}':
            self.send_json(HTTPStatus.FORBIDDEN, {'error': '请求来源不匹配。'})
            return False
        return True

    def _workspace_id(self):
        value = self.headers.get('X-Kitchen-Workspace', '')
        return value if UUID.fullmatch(value) else None

    def do_GET(self):
        if not self._local_request():
            return
        path = unquote(urlsplit(self.path).path)
        if path == '/web/workspace':
            self._read_workspace()
            return
        if path.startswith('/demo/'):
            super().do_GET()
            return
        file = STATIC.get(path)
        if path.startswith('/assets/'):
            asset = path.removeprefix('/assets/')
            candidate = (ASSETS / asset).resolve()
            if candidate.is_relative_to(ASSETS) and candidate.suffix in {'.jpg', '.png', '.json'}:
                file = art_path(RECIPE_ART, asset) or candidate
        if file is None or not file.is_file():
            self.send_error(HTTPStatus.NOT_FOUND)
            return
        content = None
        if path == '/assets/recipe_library.json':
            content = published_catalog()
        elif path.startswith('/assets/'):
            content = merged_asset(file, ART_MANIFEST)
        if content is None:
            content = file.read_bytes()
        mime = mimetypes.guess_type(file.name)[0] or 'application/octet-stream'
        self.send_response(HTTPStatus.OK)
        self.send_header('Content-Type', mime + ('; charset=utf-8' if mime.startswith('text/') else ''))
        self.send_header('Content-Length', str(len(content)))
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Cache-Control', 'no-cache')
        self.end_headers()
        try:
            self.wfile.write(content)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _read_workspace(self):
        key = self._workspace_id()
        if not key:
            self.send_json(400, {'error': '工作台编号无效。'})
            return
        revision, snapshot = read_workspace(self.server.data_path, key)
        self.send_json(200, {'revision': revision, 'state': snapshot})

    def do_PUT(self):
        if not self._local_request():
            return
        key = self._workspace_id()
        if self.path != '/web/workspace' or not key:
            self.send_json(400, {'error': '工作台编号或保存地址无效。'})
            return
        try:
            length = int(self.headers.get('Content-Length', '0'))
            if not 1 <= length <= 512_000:
                self.send_json(413, {'error': '保存内容过大。'})
                return
            payload = json.loads(self.rfile.read(length))
            revision = payload['revision']
            snapshot = payload['state']
            if type(revision) is not int or revision < 0 or not isinstance(snapshot, dict):
                raise ValueError
        except (KeyError, TypeError, ValueError):
            self.send_json(400, {'error': '保存内容格式不正确。'})
            return
        updated = write_workspace(self.server.data_path, key, revision, snapshot)
        if updated is None:
            self.send_json(409, {'error': '另一个页面更新了记录，请刷新后再继续。'})
            return
        self.send_json(200, {'revision': updated})

    def do_POST(self):
        if not self._local_request():
            return
        if self.path != '/web/recommend-menu':
            super().do_POST()
            return
        try:
            length = int(self.headers.get('Content-Length', '0'))
            if not 1 <= length <= 64_000:
                self.send_json(413, {'error': '本餐设置内容过大。'})
                return
            payload = json.loads(self.rfile.read(length))
            if not isinstance(payload, dict):
                raise ValueError
            check_updated_menu(payload, ART_MANIFEST)
            self.send_json(200, recommend_from_catalog(payload, RECIPE_INDEX))
        except ServiceError as error:
            self.send_json(error.status, {'error': str(error)})
        except (ValueError, UnicodeError):
            self.send_json(400, {'error': '请检查本餐设置后重试。'})


def _up_to_date(output, dependencies):
    return output.exists() and all(output.stat().st_mtime_ns >= source.stat().st_mtime_ns
                                   for source in dependencies)


def compile_planner():
    source = FRONTEND / 'planner.dart'
    output = STATIC['/planner.js']
    dependencies = [*FRONTEND.glob('*.dart'), *(PROJECT / 'mobile' / 'lib').glob('*.dart')]
    index_dependencies = [*dependencies, ASSETS / 'recipe_library.json', ASSETS / 'recipe_localizations.json']
    build_planner = not _up_to_date(output, dependencies)
    index_dependencies.append(Path(__file__).with_name('recipe_art.py'))
    if ART_MANIFEST.is_file():
        index_dependencies.append(ART_MANIFEST)
    additional_catalog = ART_MANIFEST.with_name('additional_recipes.json')
    if additional_catalog.is_file():
        index_dependencies.append(additional_catalog)
    snapshot = ASSETS / 'desktop' / 'recipe_library.json'
    if snapshot.is_file():
        index_dependencies.append(snapshot)
    build_index = not _up_to_date(RECIPE_INDEX, index_dependencies)
    if not build_planner and not build_index:
        return
    dart = os.getenv('KITCHEN_DART') or shutil.which('dart.exe')
    if not dart and os.name == 'nt':
        flutter = shutil.which('flutter.bat')
        if flutter:
            vm = Path(flutter).parent / 'cache' / 'dart-sdk' / 'bin' / 'dart.exe'
            if vm.is_file():
                dart = str(vm)
    dart = dart or shutil.which('dart')
    if not dart:
        raise SystemExit('请先安装 Flutter 或 Dart，并把 Flutter 的 bin 目录加入 PATH。')
    output.parent.mkdir(parents=True, exist_ok=True)
    if build_planner:
        subprocess.run([dart, 'compile', 'js', '-O2', str(source), '-o', str(output)], check=True)
    if build_index:
        with TemporaryDirectory(dir=output.parent) as temporary:
            generated = Path(temporary) / RECIPE_INDEX.name
            subprocess.run([dart, 'run', str(FRONTEND / 'export_recipe_catalog.dart'), str(generated)],
                           check=True, cwd=PROJECT)
            refresh_index(generated, ASSETS / 'recipe_library.json', ART_MANIFEST, published_catalog())
            generated.replace(RECIPE_INDEX)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port', type=int, default=8770)
    parser.add_argument('--data', type=Path, default=WEB_RUNTIME / 'runtime' / 'kitchen.sqlite3')
    parser.add_argument('--open', action='store_true', help='open the demo in the default browser')
    args = parser.parse_args()
    compile_planner()
    data_path = args.data.resolve()
    prepare_database(data_path)
    with MenuServer(('127.0.0.1', args.port), DesktopHandler) as server:
        server.data_path = data_path
        url = f'http://127.0.0.1:{server.server_port}/'
        print(f'知味厨房已启动  {url}', flush=True)
        if args.open:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()

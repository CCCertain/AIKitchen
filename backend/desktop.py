"""Local desktop demo. Serve the interface and share the existing menu API."""

import argparse
from http import HTTPStatus
import json
import mimetypes
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from urllib.parse import unquote, urlsplit
import webbrowser

PROJECT = Path(__file__).resolve().parent.parent
FRONTEND = PROJECT / 'frontend'
WEB_RUNTIME = PROJECT / 'web'
sys.path.insert(0, str(PROJECT))
from backend.demo_server import Handler, MenuServer
from database.workspace import prepare_database, read_workspace, write_workspace

ASSETS = PROJECT / 'mobile' / 'assets'
UUID = re.compile(r'[a-f0-9-]{36}')
STATIC = {
    '/': FRONTEND / 'index.html',
    '/style.css': FRONTEND / 'style.css',
    '/app.js': FRONTEND / 'app.js',
    '/planner.js': WEB_RUNTIME / 'build' / 'planner.js',
}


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
            candidate = (ASSETS / path.removeprefix('/assets/')).resolve()
            if candidate.is_relative_to(ASSETS) and candidate.suffix in {'.jpg', '.png', '.json'}:
                file = candidate
        if file is None or not file.is_file():
            self.send_error(HTTPStatus.NOT_FOUND)
            return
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
        if self._local_request():
            super().do_POST()


def compile_planner():
    source = FRONTEND / 'planner.dart'
    output = STATIC['/planner.js']
    dependencies = [*FRONTEND.glob('*.dart'), *(PROJECT / 'mobile' / 'lib').glob('*.dart')]
    if output.exists() and all(output.stat().st_mtime >= p.stat().st_mtime for p in dependencies):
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
    subprocess.run([dart, 'compile', 'js', '-O2', str(source), '-o', str(output)], check=True)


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

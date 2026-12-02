"""Run the project demo API with a local SQLite read endpoint for class."""

import argparse
import sqlite3

from backend.demo_server import Handler, MenuServer
from database import DATABASE_PATH, list_menu_dishes
from run_demo import prepare_demo


class ClassroomHandler(Handler):
    def do_GET(self):
        if self.path != '/classroom/menu':
            super().do_GET()
            return
        try:
            rows = list_menu_dishes(DATABASE_PATH)
        except sqlite3.Error:
            self.send_json(500, {'error': '数据库暂时不可读，请重新运行演示。'})
            return
        self.send_json(200, {'source': 'local_sqlite', 'is_fixture': True, 'rows': rows})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--port', type=int, default=8766)
    args = parser.parse_args()
    prepare_demo()
    with MenuServer(('127.0.0.1', args.port), ClassroomHandler) as server:
        port = server.server_address[1]
        print(f'服务状态  http://127.0.0.1:{port}/demo/health', flush=True)
        print(f'菜单查询  http://127.0.0.1:{port}/classroom/menu', flush=True)
        print('结束演示时按 Ctrl+C，或点击 PyCharm 的停止按钮。', flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()

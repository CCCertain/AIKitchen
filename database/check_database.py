"""Write, read, and query a sample workspace in a temporary SQLite database."""

from contextlib import closing
from pathlib import Path
import sqlite3
from tempfile import TemporaryDirectory

from workspace import prepare_database, read_workspace, write_workspace


def main():
    with TemporaryDirectory() as temp:
        path = Path(temp) / 'kitchen-example.sqlite3'
        prepare_database(path)
        example = {'current': {'phase': 'review'}, 'history': [], 'favorites': ['egg'], 'posts': []}
        revision = write_workspace(path, 'example-workspace', 0, example)
        if revision != 1 or read_workspace(path, 'example-workspace') != (1, example):
            raise RuntimeError('写入后读回的工作台和预期不一致。')
        if write_workspace(path, 'example-workspace', 0, {}) is not None:
            raise RuntimeError('旧版本不应覆盖新数据。')
        print('SQLite 写入并读回成功，旧版本写入被拒绝。')
        with closing(sqlite3.connect(path)) as db:
            print('实际表名：', db.execute("SELECT name FROM sqlite_master WHERE name = 'workspaces'").fetchone()[0])
            sql = Path(__file__).with_name('queries.sql').read_text(encoding='utf-8')
            cursor = db.execute(sql)
            print(' | '.join(column[0] for column in cursor.description))
            for row in cursor:
                print(' | '.join(str(field) for field in row))


if __name__ == '__main__':
    main()

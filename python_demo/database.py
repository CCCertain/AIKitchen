"""Use SQLite to save and query the classroom menu."""

from contextlib import closing
from pathlib import Path
import sqlite3


ROOT = Path(__file__).resolve().parent
DATABASE_PATH = ROOT / 'runtime' / 'kitchen_demo.sqlite3'


def _connect(path):
    connection = sqlite3.connect(path)
    connection.row_factory = sqlite3.Row
    connection.execute('PRAGMA foreign_keys = ON')
    return connection


def save_menu(path, recipes, *, menu_key, title, people, dish_ids):
    path.parent.mkdir(parents=True, exist_ok=True)
    schema = (ROOT / 'schema.sql').read_text(encoding='utf-8')
    with closing(_connect(path)) as connection:
        connection.executescript(schema)
        with connection:
            connection.executemany(
                'INSERT INTO recipes(dish_id, name) VALUES (?, ?) '
                'ON CONFLICT(dish_id) DO UPDATE SET name = excluded.name',
                recipes,
            )
            connection.execute(
                'INSERT INTO menus(menu_key, title, people) VALUES (?, ?, ?) '
                'ON CONFLICT(menu_key) DO UPDATE SET '
                'title = excluded.title, people = excluded.people',
                (menu_key, title, people),
            )
            connection.execute('DELETE FROM menu_items WHERE menu_key = ?', (menu_key,))
            connection.executemany(
                'INSERT INTO menu_items(menu_key, dish_id, serve_order) VALUES (?, ?, ?)',
                [(menu_key, dish_id, position) for position, dish_id in enumerate(dish_ids, 1)],
            )


def list_menu_dishes(path):
    query = (ROOT / 'queries.sql').read_text(encoding='utf-8')
    with closing(_connect(path)) as connection:
        return [dict(row) for row in connection.execute(query)]

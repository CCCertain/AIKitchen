"""Read and write the SQLite workspace snapshots used by the desktop web app."""

from contextlib import closing
import json
from pathlib import Path
import sqlite3


SCHEMA = Path(__file__).with_name('schema.sql')


def prepare_database(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(path)) as db, db:
        db.executescript(SCHEMA.read_text(encoding='utf-8'))


def read_workspace(path, key):
    with closing(sqlite3.connect(path)) as db:
        row = db.execute('SELECT revision, snapshot FROM workspaces WHERE id = ?', (key,)).fetchone()
    return (0, None) if row is None else (row[0], json.loads(row[1]))


def write_workspace(path, key, revision, snapshot):
    """Save atomically, returning the next revision or None on a conflict."""
    data = json.dumps(snapshot, ensure_ascii=False)
    with closing(sqlite3.connect(path)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        row = db.execute('SELECT revision FROM workspaces WHERE id = ?', (key,)).fetchone()
        if (row[0] if row else 0) != revision:
            return None
        new_revision = revision + 1
        db.execute(
            """INSERT INTO workspaces (id, revision, snapshot) VALUES (?, ?, ?)
               ON CONFLICT(id) DO UPDATE SET
                 revision=excluded.revision,
                 snapshot=excluded.snapshot,
                 updated_at=CURRENT_TIMESTAMP""",
            (key, new_revision, data),
        )
    return new_revision

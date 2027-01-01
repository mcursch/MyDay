"""Small, single-user SQLite store for day entries."""
from __future__ import annotations

import json
import sqlite3
from datetime import datetime, timezone
from pathlib import Path
from uuid import uuid4


# Every imported row has an owner so real accounts can be added without reshaping data.
OWNER = "owner"


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


class Store:
    def __init__(self, path: str | Path):
        self.path = str(path)
        Path(self.path).parent.mkdir(parents=True, exist_ok=True)
        with self.connect() as db:
            db.execute("""CREATE TABLE IF NOT EXISTS entries (
                id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL,
                details TEXT NOT NULL DEFAULT '', starts_at TEXT,
                completed INTEGER NOT NULL DEFAULT 0,
                created_at TEXT NOT NULL, updated_at TEXT NOT NULL
            )""")
            db.execute("CREATE INDEX IF NOT EXISTS entries_kind_date ON entries(kind, starts_at)")
            db.execute("""CREATE TABLE IF NOT EXISTS expenses (
                id TEXT PRIMARY KEY, title TEXT NOT NULL, amount_cents INTEGER NOT NULL,
                category TEXT NOT NULL, spent_on TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '',
                created_at TEXT NOT NULL, updated_at TEXT NOT NULL
            )""")
            db.execute("CREATE INDEX IF NOT EXISTS expenses_spent_on ON expenses(spent_on)")
            db.execute("""CREATE TABLE IF NOT EXISTS imports (
                user_id TEXT NOT NULL, source TEXT NOT NULL, external_id TEXT NOT NULL,
                kind TEXT NOT NULL, title TEXT NOT NULL, detail TEXT NOT NULL DEFAULT '',
                day TEXT NOT NULL, starts_at TEXT, ends_at TEXT,
                all_day INTEGER NOT NULL DEFAULT 0, data TEXT NOT NULL DEFAULT '{}',
                synced_at TEXT NOT NULL, PRIMARY KEY (user_id, source, external_id)
            )""")
            db.execute("CREATE INDEX IF NOT EXISTS imports_day ON imports(user_id, day)")

    def connect(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.row_factory = sqlite3.Row
        return db

    @staticmethod
    def as_dict(row):
        return {**dict(row), "completed": bool(row["completed"])}

    def list(self, kind=None, limit=100, offset=0):
        sql = "SELECT * FROM entries"
        args = []
        if kind:
            sql += " WHERE kind = ?"
            args.append(kind)
        sql += " ORDER BY COALESCE(starts_at, created_at) DESC, id DESC LIMIT ? OFFSET ?"
        args.extend((limit, offset))
        with self.connect() as db:
            return [self.as_dict(row) for row in db.execute(sql, args)]

    def get(self, entry_id):
        with self.connect() as db:
            row = db.execute("SELECT * FROM entries WHERE id = ?", (entry_id,)).fetchone()
            return self.as_dict(row) if row else None

    def create(self, data):
        entry_id, now = str(uuid4()), utc_now()
        with self.connect() as db:
            db.execute("INSERT INTO entries (id,kind,title,details,starts_at,completed,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?)",
                (entry_id, data["kind"], data["title"], data.get("details", ""), data.get("starts_at"), False, now, now))
        return self.get(entry_id)

    def update(self, entry_id, fields):
        if not self.get(entry_id):
            return None
        if fields:
            fields = {**fields, "updated_at": utc_now()}
            assignment = ", ".join(f"{column} = ?" for column in fields)
            with self.connect() as db:
                db.execute(f"UPDATE entries SET {assignment} WHERE id = ?", (*fields.values(), entry_id))
        return self.get(entry_id)

    def delete(self, entry_id):
        with self.connect() as db:
            cur = db.execute("DELETE FROM entries WHERE id = ?", (entry_id,))
            return cur.rowcount > 0

    def list_expenses(self, limit=100, offset=0):
        with self.connect() as db:
            return [dict(row) for row in db.execute(
                "SELECT * FROM expenses ORDER BY spent_on DESC, created_at DESC, id DESC LIMIT ? OFFSET ?", (limit, offset))]

    def get_expense(self, expense_id):
        with self.connect() as db:
            row = db.execute("SELECT * FROM expenses WHERE id = ?", (expense_id,)).fetchone()
            return dict(row) if row else None

    def create_expense(self, data):
        expense_id, now = str(uuid4()), utc_now()
        with self.connect() as db:
            db.execute("INSERT INTO expenses (id,title,amount_cents,category,spent_on,notes,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?)",
                (expense_id, data["title"], data["amount_cents"], data["category"], data["spent_on"], data["notes"], now, now))
        return self.get_expense(expense_id)

    def update_expense(self, expense_id, fields):
        if not self.get_expense(expense_id):
            return None
        if fields:
            fields = {**fields, "updated_at": utc_now()}
            assignment = ", ".join(f"{column} = ?" for column in fields)
            with self.connect() as db:
                db.execute(f"UPDATE expenses SET {assignment} WHERE id = ?", (*fields.values(), expense_id))
        return self.get_expense(expense_id)

    def delete_expense(self, expense_id):
        with self.connect() as db:
            return db.execute("DELETE FROM expenses WHERE id = ?", (expense_id,)).rowcount > 0

    def replace_imports(self, source, first_day, last_day, items, user_id=OWNER):
        """Make stored rows for these days match the source exactly, including its deletions."""
        now = utc_now()
        with self.connect() as db:
            db.execute("DELETE FROM imports WHERE user_id = ? AND source = ? AND day BETWEEN ? AND ?",
                       (user_id, source, first_day, last_day))
            db.executemany("INSERT OR REPLACE INTO imports VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", [
                (user_id, source, i["external_id"], i["kind"], i["title"], i["detail"], i["day"],
                 i["starts_at"], i["ends_at"], i["all_day"], json.dumps(i["data"]), now) for i in items])

    def list_imports(self, first_day, last_day, user_id=OWNER):
        with self.connect() as db:
            rows = db.execute("""SELECT source, external_id, kind, title, detail, day, starts_at, ends_at, all_day, data, synced_at
                FROM imports WHERE user_id = ? AND day BETWEEN ? AND ? ORDER BY day, starts_at, external_id""",
                (user_id, first_day, last_day))
            return [{**dict(r), "all_day": bool(r["all_day"]), "data": json.loads(r["data"])} for r in rows]

    def delete_imports(self, source, user_id=OWNER):
        with self.connect() as db:
            db.execute("DELETE FROM imports WHERE user_id = ? AND source = ?", (user_id, source))

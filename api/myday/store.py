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
            db.execute("""CREATE TABLE IF NOT EXISTS connections (
                user_id TEXT NOT NULL, provider TEXT NOT NULL, secret TEXT NOT NULL,
                last_sync TEXT, error TEXT, PRIMARY KEY (user_id, provider)
            )""")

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
            self._put_imports(db, source, items, user_id, now)

    @staticmethod
    def _put_imports(db, source, items, user_id, now):
        db.executemany("INSERT OR REPLACE INTO imports VALUES (?,?,?,?,?,?,?,?,?,?,?,?)", [
            (user_id, source, i["external_id"], i["kind"], i["title"], i["detail"], i["day"],
             i["starts_at"], i["ends_at"], i["all_day"], json.dumps(i["data"]), now) for i in items])

    def merge_imports(self, source, items, removed_ids, user_id=OWNER):
        """Apply a provider's incremental changes."""
        with self.connect() as db:
            db.executemany("DELETE FROM imports WHERE user_id = ? AND source = ? AND external_id = ?",
                           [(user_id, source, i) for i in removed_ids])
            self._put_imports(db, source, items, user_id, utc_now())

    def list_imports(self, first_day, last_day, kinds, user_id=OWNER):
        with self.connect() as db:
            rows = db.execute(f"""SELECT source, external_id, kind, title, detail, day, starts_at, ends_at, all_day, data, synced_at
                FROM imports WHERE user_id = ? AND day BETWEEN ? AND ? AND kind IN ({",".join("?" * len(kinds))})
                ORDER BY day, starts_at, external_id""", (user_id, first_day, last_day, *kinds))
            return [{**dict(r), "all_day": bool(r["all_day"]), "data": json.loads(r["data"])} for r in rows]

    def delete_imports(self, source, user_id=OWNER):
        with self.connect() as db:
            db.execute("DELETE FROM imports WHERE user_id = ? AND source = ?", (user_id, source))

    def list_connections(self, user_id=OWNER):
        with self.connect() as db:
            return [dict(r) for r in db.execute("SELECT provider, last_sync, error FROM connections WHERE user_id = ?", (user_id,))]

    def get_connection(self, provider, user_id=OWNER):
        with self.connect() as db:
            return db.execute("SELECT secret FROM connections WHERE user_id = ? AND provider = ?", (user_id, provider)).fetchone()

    def save_connection(self, provider, secret, user_id=OWNER):
        with self.connect() as db:
            db.execute("""INSERT INTO connections (user_id, provider, secret) VALUES (?,?,?)
                ON CONFLICT (user_id, provider) DO UPDATE SET secret = excluded.secret""", (user_id, provider, secret))

    def mark_connection(self, provider, last_sync, error, user_id=OWNER):
        with self.connect() as db:
            db.execute("UPDATE connections SET last_sync = COALESCE(?, last_sync), error = ? WHERE user_id = ? AND provider = ?",
                       (last_sync, error, user_id, provider))

    def delete_connection(self, provider, user_id=OWNER):
        with self.connect() as db:
            db.execute("DELETE FROM connections WHERE user_id = ? AND provider = ?", (user_id, provider))


def combine_sources(rows):
    """Show one health row per day and drop Oura workouts that Apple Health also reported."""
    apple_starts = [datetime.fromisoformat(r["starts_at"]) for r in rows
                    if r["source"] == "apple_health" and r["kind"] == "workout" and r["starts_at"]]
    combined, days = [], {}
    for row in rows:
        if row["kind"] == "health":
            # Oura is the better source for sleep and recovery; the phone for movement.
            existing = days.get(row["day"])
            if existing is None:
                days[row["day"]] = {**row}
                combined.append(days[row["day"]])
                continue
            oura, apple = (row, existing) if row["source"] == "oura" else (existing, row)
            movement = {k: v for k, v in apple["data"].items() if k in ("steps", "kcal")}
            existing.update(source="combined", data={**apple["data"], **oura["data"], **movement})
        elif row["source"] == "oura" and row["starts_at"] and any(
                abs((datetime.fromisoformat(row["starts_at"]) - s).total_seconds()) < 600 for s in apple_starts):
            continue
        else:
            combined.append(row)
    return combined

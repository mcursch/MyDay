"""Small, single-user SQLite store for day entries."""
from __future__ import annotations

from collections import Counter
import json
import sqlite3
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4


# Every imported row has an owner so real accounts can be added without reshaping data.
OWNER = "owner"


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def streak(days: set[str], today: date) -> int:
    """Days in a row up to today. An unfinished today does not break it until tomorrow."""
    day = today if today.isoformat() in days else today - timedelta(days=1)
    count = 0
    while day.isoformat() in days:
        count, day = count + 1, day - timedelta(days=1)
    return count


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
            for table in ("entries", "expenses"):
                if "user_id" not in {row["name"] for row in db.execute(f"PRAGMA table_info({table})")}:
                    db.execute(f"ALTER TABLE {table} ADD COLUMN user_id TEXT NOT NULL DEFAULT '{OWNER}'")
            if "exercises" not in {row["name"] for row in db.execute("PRAGMA table_info(entries)")}:
                db.execute("ALTER TABLE entries ADD COLUMN exercises TEXT NOT NULL DEFAULT '[]'")
            db.execute("""CREATE TABLE IF NOT EXISTS users (
                id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE, password TEXT NOT NULL, created_at TEXT NOT NULL
            )""")
            db.execute("""CREATE TABLE IF NOT EXISTS sessions (
                token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL, label TEXT NOT NULL,
                created_at TEXT NOT NULL, expires_at TEXT NOT NULL
            )""")
            db.execute("""CREATE TABLE IF NOT EXISTS strength_profiles (user_id TEXT PRIMARY KEY, standard TEXT NOT NULL)""")
            db.execute("""CREATE TABLE IF NOT EXISTS bodyweights (
                user_id TEXT NOT NULL, day TEXT NOT NULL, kg REAL NOT NULL, unit TEXT NOT NULL, PRIMARY KEY (user_id, day)
            )""")
            db.execute("""CREATE TABLE IF NOT EXISTS lift_maxes (
                user_id TEXT NOT NULL, lift TEXT NOT NULL, weight REAL, reps INTEGER NOT NULL, unit TEXT NOT NULL,
                set_at TEXT NOT NULL, PRIMARY KEY (user_id, lift)
            )""")
            db.execute("""CREATE TABLE IF NOT EXISTS balances (
                user_id TEXT NOT NULL, source TEXT NOT NULL, account TEXT NOT NULL, at TEXT NOT NULL,
                value REAL NOT NULL, currency TEXT NOT NULL, estimated INTEGER NOT NULL, PRIMARY KEY (user_id, source, account, at)
            )""")
            db.execute("""CREATE TABLE IF NOT EXISTS habits (
                id TEXT PRIMARY KEY, user_id TEXT NOT NULL, title TEXT NOT NULL, icon TEXT NOT NULL,
                unit TEXT NOT NULL, target REAL NOT NULL, created_at TEXT NOT NULL
            )""")
            # Each day keeps the target it was judged by, so changing a goal never rewrites a streak.
            db.execute("""CREATE TABLE IF NOT EXISTS habit_days (
                habit_id TEXT NOT NULL, day TEXT NOT NULL, amount REAL NOT NULL, target REAL NOT NULL, PRIMARY KEY (habit_id, day)
            )""")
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
        return {**{k: row[k] for k in row.keys() if k != "user_id"}, "completed": bool(row["completed"]), "exercises": json.loads(row["exercises"])}

    def list(self, kind=None, limit=100, offset=0, user_id=OWNER):
        sql = "SELECT * FROM entries WHERE user_id = ?"
        args = [user_id]
        if kind:
            sql += " AND kind = ?"
            args.append(kind)
        sql += " ORDER BY COALESCE(starts_at, created_at) DESC, id DESC LIMIT ? OFFSET ?"
        args.extend((limit, offset))
        with self.connect() as db:
            return [self.as_dict(row) for row in db.execute(sql, args)]

    def get(self, entry_id, user_id=OWNER):
        with self.connect() as db:
            row = db.execute("SELECT * FROM entries WHERE id = ? AND user_id = ?", (entry_id, user_id)).fetchone()
            return self.as_dict(row) if row else None

    def create(self, data, user_id=OWNER):
        entry_id, now = str(uuid4()), utc_now()
        with self.connect() as db:
            db.execute("INSERT INTO entries (id,kind,title,details,starts_at,completed,created_at,updated_at,user_id,exercises) VALUES (?,?,?,?,?,?,?,?,?,?)",
                (entry_id, data["kind"], data["title"], data.get("details", ""), data.get("starts_at"), False, now, now, user_id, json.dumps(data.get("exercises", []))))
        return self.get(entry_id, user_id)

    def update(self, entry_id, fields, user_id=OWNER):
        if not self.get(entry_id, user_id):
            return None
        if fields:
            fields = {**fields, "updated_at": utc_now()}
            if "exercises" in fields:
                fields["exercises"] = json.dumps(fields["exercises"])
            assignment = ", ".join(f"{column} = ?" for column in fields)
            with self.connect() as db:
                db.execute(f"UPDATE entries SET {assignment} WHERE id = ? AND user_id = ?", (*fields.values(), entry_id, user_id))
        return self.get(entry_id, user_id)

    def delete(self, entry_id, user_id=OWNER):
        with self.connect() as db:
            cur = db.execute("DELETE FROM entries WHERE id = ? AND user_id = ?", (entry_id, user_id))
            return cur.rowcount > 0

    def strength_profile(self, user_id=OWNER):
        """The chosen standard, and weigh-ins from oldest to newest."""
        with self.connect() as db:
            profile = db.execute("SELECT standard FROM strength_profiles WHERE user_id = ?", (user_id,)).fetchone()
            weights = db.execute("SELECT day, kg, unit FROM bodyweights WHERE user_id = ? ORDER BY day", (user_id,)).fetchall()
            return profile["standard"] if profile else None, [dict(row) for row in weights]

    def save_strength_profile(self, standard, kg, unit, day, user_id=OWNER):
        with self.connect() as db:
            db.execute("INSERT OR REPLACE INTO strength_profiles VALUES (?,?)", (user_id, standard))
            latest = db.execute("SELECT kg, unit FROM bodyweights WHERE user_id = ? ORDER BY day DESC LIMIT 1", (user_id,)).fetchone()
            if not latest or abs(latest["kg"] - kg) > 0.001 or latest["unit"] != unit:
                db.execute("INSERT OR REPLACE INTO bodyweights VALUES (?,?,?,?)", (user_id, day, kg, unit))

    def list_maxes(self, user_id=OWNER):
        with self.connect() as db:
            return [dict(row) for row in db.execute("SELECT lift, weight, reps, unit, set_at FROM lift_maxes WHERE user_id = ?", (user_id,))]

    def save_max(self, lift, weight, reps, unit, user_id=OWNER):
        with self.connect() as db:
            db.execute("INSERT OR REPLACE INTO lift_maxes VALUES (?,?,?,?,?,?)", (user_id, lift, weight, reps, unit, utc_now()))

    def delete_max(self, lift, user_id=OWNER):
        with self.connect() as db:
            db.execute("DELETE FROM lift_maxes WHERE user_id = ? AND lift = ?", (user_id, lift))

    def list_expenses(self, limit=100, offset=0, user_id=OWNER):
        with self.connect() as db:
            return [dict(row) for row in db.execute(
                "SELECT id, title, amount_cents, category, spent_on, notes, created_at, updated_at FROM expenses WHERE user_id = ? ORDER BY spent_on DESC, created_at DESC, id DESC LIMIT ? OFFSET ?", (user_id, limit, offset))]

    def get_expense(self, expense_id, user_id=OWNER):
        with self.connect() as db:
            row = db.execute("SELECT id, title, amount_cents, category, spent_on, notes, created_at, updated_at FROM expenses WHERE id = ? AND user_id = ?", (expense_id, user_id)).fetchone()
            return dict(row) if row else None

    def create_expense(self, data, user_id=OWNER):
        expense_id, now = str(uuid4()), utc_now()
        with self.connect() as db:
            db.execute("INSERT INTO expenses (id,title,amount_cents,category,spent_on,notes,created_at,updated_at,user_id) VALUES (?,?,?,?,?,?,?,?,?)",
                (expense_id, data["title"], data["amount_cents"], data["category"], data["spent_on"], data["notes"], now, now, user_id))
        return self.get_expense(expense_id, user_id)

    def update_expense(self, expense_id, fields, user_id=OWNER):
        if not self.get_expense(expense_id, user_id):
            return None
        if fields:
            fields = {**fields, "updated_at": utc_now()}
            assignment = ", ".join(f"{column} = ?" for column in fields)
            with self.connect() as db:
                db.execute(f"UPDATE expenses SET {assignment} WHERE id = ? AND user_id = ?", (*fields.values(), expense_id, user_id))
        return self.get_expense(expense_id, user_id)

    def delete_expense(self, expense_id, user_id=OWNER):
        with self.connect() as db:
            return db.execute("DELETE FROM expenses WHERE id = ? AND user_id = ?", (expense_id, user_id)).rowcount > 0

    def list_habits(self, today: date, user_id=OWNER):
        """Habits with the last week of amounts, and a year of how many were done each day. `today` is the user's own calendar day."""
        with self.connect() as db:
            habits = [dict(r) for r in db.execute("SELECT id, title, icon, unit, target, created_at FROM habits WHERE user_id = ? ORDER BY created_at, id", (user_id,))]
            rows = db.execute("""SELECT habit_id, day, amount, amount >= habit_days.target AS done FROM habit_days
                JOIN habits ON habits.id = habit_id WHERE user_id = ? AND day <= ?""", (user_id, today.isoformat())).fetchall()
        week_ago = (today - timedelta(days=6)).isoformat()
        # A habit counts from the day it was added, or an earlier day it was logged for. Before that it was not missed.
        starts = {h["id"]: min(h.pop("created_at")[:10], today.isoformat()) for h in habits}
        done = {}
        week = {}
        for r in rows:
            starts[r["habit_id"]] = min(starts[r["habit_id"]], r["day"])
            if r["done"]:
                done.setdefault(r["habit_id"], set()).add(r["day"])
            if r["day"] >= week_ago:
                week.setdefault(r["habit_id"], {})[r["day"]] = {"amount": r["amount"], "done": bool(r["done"])}
        counts = Counter(day for days in done.values() for day in days)
        year_ago = (today - timedelta(days=370)).isoformat()
        progress = {day: {"done": count, "total": sum(start <= day for start in starts.values())} for day, count in sorted(counts.items()) if day >= year_ago}
        return {"streak": streak(set().union(*done.values()), today), "progress": progress,
                "habits": [{**h, "streak": streak(done.get(h["id"], set()), today), "week": week.get(h["id"], {})} for h in habits]}

    def create_habit(self, data, user_id=OWNER):
        habit_id = str(uuid4())
        with self.connect() as db:
            db.execute("INSERT INTO habits VALUES (?,?,?,?,?,?,?)", (habit_id, user_id, data["title"], data["icon"], data["unit"], data["target"], utc_now()))
        return {"id": habit_id, **data}

    def update_habit(self, habit_id, data, user_id=OWNER):
        with self.connect() as db:
            return db.execute("UPDATE habits SET title = ?, icon = ?, unit = ?, target = ? WHERE id = ? AND user_id = ?",
                              (data["title"], data["icon"], data["unit"], data["target"], habit_id, user_id)).rowcount > 0

    def log_habit(self, habit_id, day, amount, user_id=OWNER):
        """Set the day's total. Sending the same total twice is harmless."""
        with self.connect() as db:
            habit = db.execute("SELECT target FROM habits WHERE id = ? AND user_id = ?", (habit_id, user_id)).fetchone()
            if not habit:
                return False
            if amount:
                db.execute("INSERT OR REPLACE INTO habit_days VALUES (?,?,?,?)", (habit_id, day, amount, habit["target"]))
            else:
                db.execute("DELETE FROM habit_days WHERE habit_id = ? AND day = ?", (habit_id, day))
            return True

    def delete_habit(self, habit_id, user_id=OWNER):
        with self.connect() as db:
            if not db.execute("DELETE FROM habits WHERE id = ? AND user_id = ?", (habit_id, user_id)).rowcount:
                return False
            db.execute("DELETE FROM habit_days WHERE habit_id = ?", (habit_id,))
            return True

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
            db.execute("DELETE FROM balances WHERE user_id = ? AND source = ?", (user_id, source))

    def record_balances(self, source, present, values, history, user_id=OWNER):
        """Keep account values over time: `values` are known now, `history` is the provider's own daily estimate.

        Both map an account to (value, currency) or [(day, value, currency)]. An account missing from `present` is gone.
        """
        now = utc_now()
        with self.connect() as db:
            put = lambda account, at, value, currency, estimated: db.execute(
                "INSERT OR REPLACE INTO balances VALUES (?,?,?,?,?,?,?)", (user_id, source, account, at, value, currency, estimated))
            # SQLite takes the other columns from the row that holds MAX(at).
            for row in db.execute("SELECT account, value, currency, MAX(at) FROM balances WHERE user_id = ? AND source = ? GROUP BY account", (user_id, source)).fetchall():
                if row["account"] not in present and row["value"]:
                    put(row["account"], now, 0, row["currency"], False)
            for account, (value, currency) in values.items():
                put(account, now, value, currency, False)
            for account, days in history.items():
                if days:
                    db.execute("DELETE FROM balances WHERE user_id = ? AND source = ? AND account = ? AND estimated AND at >= ?",
                               (user_id, source, account, min(d[0] for d in days)))
                for day, value, currency in days:
                    put(account, f"{day}T21:00:00Z", value, currency, True)  # About when US markets close.
            # Hourly detail is only useful for a week. After that, the last value of each day is enough.
            week_ago = (datetime.now(timezone.utc) - timedelta(days=8)).isoformat()
            db.execute("""DELETE FROM balances WHERE user_id = ? AND source = ? AND NOT estimated AND at < ? AND (account, at) NOT IN (
                SELECT account, MAX(at) FROM balances WHERE user_id = ? AND source = ? AND NOT estimated GROUP BY account, substr(at, 1, 10))""",
                       (user_id, source, week_ago, user_id, source))

    def portfolio(self, user_id=OWNER):
        """Total value over time. Estimates fill in only the time before an account was first recorded."""
        with self.connect() as db:
            rows = db.execute("SELECT source, account, at, value, currency, estimated FROM balances WHERE user_id = ? ORDER BY at", (user_id,)).fetchall()
        currencies = [r["currency"] for r in rows]
        if not rows:
            return None
        currency = "USD" if "USD" in currencies else currencies[-1]
        began = {}
        for r in rows:
            if not r["estimated"]:
                began.setdefault((r["source"], r["account"]), r["at"])
        latest, totals, estimated = {}, {}, False
        for r in rows:
            key = (r["source"], r["account"])
            if r["currency"] != currency or (r["estimated"] and r["at"] >= began.get(key, "9999")):
                continue
            estimated = estimated or bool(r["estimated"])
            latest[key] = r["value"]
            totals[r["at"]] = round(sum(latest.values()), 2)
        return {"currency": currency, "estimated": estimated, "mixed": len(set(currencies)) > 1,
                "points": [{"t": int(datetime.fromisoformat(at).timestamp()), "v": value} for at, value in totals.items()]}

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

    def all_connections(self):
        with self.connect() as db:
            return [(r["user_id"], r["provider"]) for r in db.execute("SELECT user_id, provider FROM connections")]

    def has_users(self):
        with self.connect() as db:
            return db.execute("SELECT 1 FROM users LIMIT 1").fetchone() is not None

    def create_first_user(self, username, password):
        """Takes ownership of everything saved before accounts existed. False if an account already exists."""
        with self.connect() as db:
            return db.execute("""INSERT INTO users (id, username, password, created_at)
                SELECT ?,?,?,? WHERE NOT EXISTS (SELECT 1 FROM users)""", (OWNER, username, password, utc_now())).rowcount == 1

    def find_user(self, username):
        with self.connect() as db:
            return db.execute("SELECT * FROM users WHERE username = ?", (username,)).fetchone()

    def get_user(self, user_id):
        with self.connect() as db:
            return db.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()

    def set_password(self, user_id, password):
        """Also signs out every device, in case the old password was known to someone else."""
        with self.connect() as db:
            db.execute("UPDATE users SET password = ? WHERE id = ?", (password, user_id))
            db.execute("DELETE FROM sessions WHERE user_id = ?", (user_id,))

    def add_session(self, token_hash, user_id, label, expires_at):
        with self.connect() as db:
            db.execute("DELETE FROM sessions WHERE expires_at < ?", (datetime.now(timezone.utc).isoformat(),))
            db.execute("INSERT INTO sessions VALUES (?,?,?,?,?)", (token_hash, user_id, label, utc_now(), expires_at))

    def use_session(self, token_hash, new_expiry):
        with self.connect() as db:
            row = db.execute("SELECT user_id, expires_at FROM sessions WHERE token_hash = ?", (token_hash,)).fetchone()
            if not row or row["expires_at"] < datetime.now(timezone.utc).isoformat():
                return None
            if row["expires_at"][:10] != new_expiry[:10]:  # Extend at most once a day.
                db.execute("UPDATE sessions SET expires_at = ? WHERE token_hash = ?", (new_expiry, token_hash))
            return row["user_id"]

    def delete_session(self, token_hash):
        with self.connect() as db:
            db.execute("DELETE FROM sessions WHERE token_hash = ?", (token_hash,))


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

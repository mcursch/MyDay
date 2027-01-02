import sqlite3

import pytest
from fastapi.testclient import TestClient

import myday.auth
from myday.main import COOKIE, create_app
from myday.store import Store

READ, WRITE = {"Authorization": "Bearer read-test"}, {"Authorization": "Bearer write-test"}
WEB = {"X-MyDay": "1"}
ACCOUNT = {"username": "Matt", "password": "correct horse battery"}
SETUP = {**ACCOUNT, "setup_code": "write-test"}
ENTRIES = "/api/v1/entries"


def client(tmp_path):
    return TestClient(create_app(db_path=str(tmp_path / "myday.db"), read_token="read-test", write_token="write-test", static_dir=tmp_path), base_url="https://testserver")


def test_session_names_the_iphone_user(tmp_path):
    with client(tmp_path) as c:
        body = {"username": "maya", "password": "correct horse battery", "setup_code": "write-test", "client": "ios"}
        token = c.post("/api/v1/auth/setup", json=body, headers={"X-MyDay": "1"}).json()["token"]
        session = lambda value: c.get("/api/v1/auth/session", headers={"Authorization": f"Bearer {value}"}).json()
        assert session(token) == {"username": "maya", "setup_required": False}
        assert session("sign-in") == {"username": None, "setup_required": False}


def mcp(c, headers):
    return c.post("/mcp/", headers={**headers, "Accept": "application/json, text/event-stream"}, json={
        "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "list_entries", "arguments": {}}})


def test_setup_takes_over_existing_data_and_retires_shared_tokens(tmp_path):
    with client(tmp_path) as c:
        c.post(ENTRIES, headers=WRITE, json={"kind": "journal", "title": "Before accounts"})
        assert c.get("/api/v1/auth/session").json() == {"username": None, "setup_required": True}
        assert c.post("/api/v1/auth/login", headers=WEB, json=ACCOUNT).status_code == 409
        assert c.post("/api/v1/auth/setup", headers=WEB, json={**SETUP, "setup_code": "read-test"}).status_code == 403
        assert c.post("/api/v1/auth/setup", headers=WEB, json={**SETUP, "password": "short"}).status_code == 422
        reply = c.post("/api/v1/auth/setup", headers=WEB, json=SETUP)
        assert reply.status_code == 200 and reply.json() == {"token": None}
        cookie = reply.headers["set-cookie"].lower()
        assert all(flag in cookie for flag in ("httponly", "secure", "samesite=strict", "path=/"))
        assert [e["title"] for e in c.get(ENTRIES).json()] == ["Before accounts"]
        assert c.get("/api/v1/auth/session").json() == {"username": "matt", "setup_required": False}
        assert c.post("/api/v1/auth/setup", headers=WEB, json=SETUP).status_code == 409
        c.cookies.clear()
        for path in (ENTRIES, "/api/v1/expenses", "/api/v1/connections", "/api/v1/today"):
            for headers in ({}, READ, WRITE):
                assert c.get(path, headers=headers).status_code == 401
        assert c.post(ENTRIES, headers=WRITE, json={"kind": "journal", "title": "x"}).status_code == 401
        assert mcp(c, WRITE).status_code == 401
        assert "Before accounts" in mcp(c, READ).text
    raw = (tmp_path / "myday.db").read_bytes()
    assert b"correct horse" not in raw


def test_account_can_be_created_on_the_phone(tmp_path):
    with client(tmp_path) as c:
        c.post(ENTRIES, headers=WRITE, json={"kind": "journal", "title": "Before accounts"})
        reply = c.post("/api/v1/auth/setup", headers=WRITE, json={**SETUP, "client": "ios"})
        assert reply.status_code == 200 and "set-cookie" not in reply.headers
        phone = {"Authorization": "Bearer " + reply.json()["token"]}
        assert [e["title"] for e in c.get(ENTRIES, headers=phone).json()] == ["Before accounts"]
        assert c.get(ENTRIES, headers=WRITE).status_code == 401


def test_cookie_requests_need_the_same_site_header(tmp_path):
    with client(tmp_path) as c:
        c.post("/api/v1/auth/setup", headers=WEB, json=SETUP)
        entry = {"kind": "journal", "title": "x"}
        assert c.post(ENTRIES, json=entry).status_code == 401
        assert c.post(ENTRIES, headers=WEB, json=entry).status_code == 201
        token = c.cookies[COOKIE]
        assert mcp(c, {"Authorization": f"Bearer {token}"}).status_code == 401, "a session is not a Claude key"
        assert c.post("/api/v1/auth/logout", headers=WEB).status_code == 204
        c.cookies.set(COOKIE, token)
        assert c.get(ENTRIES).status_code == 401, "logout must end the session on the server"


def test_phone_session_password_change_and_expiry(tmp_path):
    with client(tmp_path) as c:
        c.post("/api/v1/auth/setup", headers=WEB, json=SETUP)
        phone = {"Authorization": "Bearer " + c.post("/api/v1/auth/login", headers=WEB, json={**ACCOUNT, "username": " MATT ", "client": "ios"}).json()["token"]}
        web = c.cookies[COOKIE]
        c.cookies.clear()
        assert c.get(ENTRIES, headers=phone).status_code == 200
        assert c.get("/api/v1/access", headers=phone).json() == {"can_write": True}
        c.cookies.set(COOKIE, web)
        change = lambda current: c.post("/api/v1/auth/password", headers=WEB, json={"current": current, "new": "another long password"})
        assert change("wrong").status_code == 403
        assert change(ACCOUNT["password"]).status_code == 200
        assert c.get(ENTRIES, headers=phone).status_code == 401, "other devices are signed out"
        c.cookies.clear()
        login = lambda password: c.post("/api/v1/auth/login", headers=WEB, json={**ACCOUNT, "password": password})
        assert login(ACCOUNT["password"]).status_code == 403
        assert login("another long password").status_code == 200
        assert c.get(ENTRIES).status_code == 200
        with sqlite3.connect(tmp_path / "myday.db") as db:
            db.execute("UPDATE sessions SET expires_at = '2020-01-01T00:00:00+00:00'")
        assert c.get(ENTRIES).status_code == 401


def test_guessing_is_limited(tmp_path, monkeypatch):
    monkeypatch.setattr(myday.auth, "MAX_FAILURES", 3)
    with client(tmp_path) as c:
        c.post("/api/v1/auth/setup", headers=WEB, json=SETUP)
        codes = [c.post("/api/v1/auth/login", headers=WEB, json={**ACCOUNT, "password": "wrong"}).status_code for _ in range(4)]
        assert codes == [403, 403, 403, 429]
        assert c.post("/api/v1/auth/login", headers=WEB, json=ACCOUNT).status_code == 429
        assert c.get(ENTRIES).status_code == 200, "devices already signed in keep working"


def test_users_cannot_reach_each_other_and_old_databases_upgrade(tmp_path):
    path = tmp_path / "myday.db"
    with sqlite3.connect(path) as db:
        db.execute("CREATE TABLE entries (id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, details TEXT NOT NULL DEFAULT '', starts_at TEXT, completed INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)")
        db.execute("INSERT INTO entries VALUES ('old','event','Old','',NULL,0,'2026-01-01','2026-01-01')")
    Store(path)
    store = Store(path)
    assert [e["id"] for e in store.list()] == ["old"]
    expense = store.create_expense({"title": "a", "amount_cents": 1, "category": "b", "spent_on": "2026-01-01", "notes": ""})
    assert store.list(user_id="other") == store.list_expenses(user_id="other") == []
    assert store.get("old", "other") is None and store.update("old", {"title": "x"}, "other") is None and not store.delete("old", "other")
    assert store.get_expense(expense["id"], "other") is None and not store.delete_expense(expense["id"], "other")
    assert "user_id" not in store.get("old") and "user_id" not in expense


@pytest.mark.parametrize("path", ["/api/v1/entries", "/api/v1/imports?first_day=2026-01-01&last_day=2026-01-02", "/api/v1/finance?first_day=2026-01-01&last_day=2026-01-02"])
def test_signed_out_is_refused(tmp_path, path):
    with client(tmp_path) as c:
        assert c.get(path).status_code == 401

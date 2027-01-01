import base64
import hashlib
import hmac
import json
from datetime import date, datetime, timedelta, timezone
from urllib.parse import parse_qs, urlparse

import httpx
from fastapi.testclient import TestClient

from myday.connectors import Connections
from myday.main import create_app
from myday.store import Store

WRITE = {"Authorization": "Bearer write-test"}
READ = {"Authorization": "Bearer read-test"}
TODAY = date.today().isoformat()
WINDOW = {"first_day": (date.today() - timedelta(days=30)).isoformat(), "last_day": (date.today() + timedelta(days=1)).isoformat()}
ENV = {"MYDAY_ENCRYPTION_KEY": "k" * 48, "OURA_CLIENT_ID": "oid", "OURA_CLIENT_SECRET": "osec",
       "SNAPTRADE_CLIENT_ID": "sid", "SNAPTRADE_CONSUMER_KEY": "skey", "PLAID_CLIENT_ID": "pid", "PLAID_SECRET": "psec"}


def app(tmp_path, handler, env=ENV):
    path = str(tmp_path / "myday.db")
    links = Connections(Store(path), env, httpx.Client(transport=httpx.MockTransport(handler)), "myday.example")
    return TestClient(create_app(db_path=path, read_token="read-test", write_token="write-test", static_dir=tmp_path, connections=links)), links


def test_unconfigured_providers_are_off(tmp_path):
    def handler(request):
        raise AssertionError("no network call expected")
    client, _ = app(tmp_path, handler, {"OURA_CLIENT_ID": "x", "OURA_CLIENT_SECRET": "y"})
    with client as c:
        assert c.get("/api/v1/connections").status_code == 401
        assert not any(p["configured"] or p["connected"] for p in c.get("/api/v1/connections", headers=READ).json())
        assert c.post("/api/v1/connections/oura/start", headers=READ).status_code == 401
        assert c.post("/api/v1/connections/oura/start", headers=WRITE).status_code == 409


def test_oura_sign_in_refresh_and_merge(tmp_path):
    used, state = [], {"fail": False}

    def handler(request):
        if request.url.path == "/oauth/token":
            form = {k: v[0] for k, v in parse_qs(request.content.decode()).items()}
            if form["grant_type"] == "authorization_code":
                challenge = base64.urlsafe_b64encode(hashlib.sha256(form["code_verifier"].encode()).digest()).rstrip(b"=").decode()
                assert challenge == state["challenge"] and form["redirect_uri"] == "https://myday.example/connect/oura/callback"
            else:
                assert form["refresh_token"] not in used, "refresh tokens are single use"
                used.append(form["refresh_token"])
            return httpx.Response(200, json={"access_token": "secret-access", "refresh_token": f"secret-refresh-{len(used)}", "expires_in": 0})
        if request.url.path == "/oauth/revoke":
            return httpx.Response(200)
        assert request.headers["authorization"] == "Bearer secret-access"
        if state["fail"]:
            return httpx.Response(403)
        name = request.url.path.rsplit("/", 1)[-1]
        rows = {"daily_sleep": [{"day": TODAY, "score": 82}], "daily_readiness": [{"day": TODAY, "score": 77}],
                "daily_activity": [{"day": TODAY, "score": None, "steps": 5000, "active_calories": 300}],
                "sleep": [{"day": TODAY, "type": "long_sleep", "total_sleep_duration": 27000, "average_hrv": 60, "lowest_heart_rate": 48},
                          {"day": TODAY, "type": "rest", "total_sleep_duration": 600, "average_hrv": 1, "lowest_heart_rate": 99}],
                "workout": [{"id": f"w{h}", "day": TODAY, "activity": "strength_training", "calories": 100.0, "label": None,
                             "start_datetime": f"{TODAY}T{h}:00:00-05:00", "end_datetime": f"{TODAY}T{h}:30:00-05:00"} for h in ("10", "12")]}[name]
        if name == "workout" and "next_token" not in request.url.params:
            return httpx.Response(200, json={"data": rows[:1], "next_token": "more"})
        return httpx.Response(200, json={"data": rows[1:] if name == "workout" else rows, "next_token": None})

    client, links = app(tmp_path, handler)
    with client as c:
        # The phone already reported the 10:00 workout and today's steps.
        phone = [{"external_id": "p", "kind": "workout", "title": "Strength training", "day": TODAY, "starts_at": f"{TODAY}T15:02:00Z"},
                 {"external_id": "d", "kind": "health", "title": "Daily health", "day": TODAY, "data": {"steps": 8000, "sleep": 400}}]
        assert c.put("/api/v1/imports/apple_health", headers=WRITE, json={**WINDOW, "items": phone}).status_code == 204
        query = parse_qs(urlparse(c.post("/api/v1/connections/oura/start", headers=WRITE).json()["url"]).query)
        state["challenge"] = query["code_challenge"][0]
        assert c.get("/connect/oura/callback", params={"state": "forged", "code": "x"}).status_code == 400
        assert c.get("/connect/oura/callback", params={"state": query["state"][0], "code": "good"}).status_code == 200
        assert c.get("/connect/oura/callback", params={"state": query["state"][0], "code": "good"}).status_code == 400
        rows = c.get("/api/v1/imports", headers=READ, params=WINDOW).json()
        health = [r for r in rows if r["kind"] == "health"]
        assert len(health) == 1
        assert health[0]["data"] == {"sleep": 450, "sleep_score": 82, "readiness": 77, "steps": 8000, "kcal": 300, "hrv": 60, "rhr": 48}
        assert sorted(r["external_id"] for r in rows if r["kind"] == "workout") == ["p", "w12"]
        assert c.post("/api/v1/connections/oura/sync", headers=WRITE).status_code == 204
        assert len(used) == 2
        state["fail"] = True
        assert "membership" in c.post("/api/v1/connections/oura/sync", headers=WRITE).json()["detail"]
        status = c.get("/api/v1/connections", headers=READ).json()[0]
        assert status["connected"] and status["last_sync"] and "403" in status["error"]
        assert len(c.get("/api/v1/imports", headers=READ, params=WINDOW).json()) == len(rows), "a failed sync keeps old data"
        assert b"secret-" not in (tmp_path / "myday.db").read_bytes()
        mcp = c.post("/mcp/", headers={**READ, "Accept": "application/json, text/event-stream"}, json={
            "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "list_entries", "arguments": {}}})
        assert mcp.status_code == 200 and "Strength" not in mcp.text and "readiness" not in mcp.text
        assert c.delete("/api/v1/connections/oura", headers=WRITE).status_code == 204
        assert not c.get("/api/v1/connections", headers=READ).json()[0]["connected"]
        assert {r["source"] for r in c.get("/api/v1/imports", headers=READ, params=WINDOW).json()} == {"apple_health"}


def test_snaptrade_signs_requests_and_stays_read_only(tmp_path):
    def handler(request):
        query, body = request.url.query.decode(), json.loads(request.content) if request.content else None
        message = json.dumps({"content": body, "path": request.url.path, "query": query}, separators=(",", ":"), sort_keys=True)
        assert request.headers["signature"] == base64.b64encode(hmac.new(b"skey", message.encode(), hashlib.sha256).digest()).decode()
        if request.url.path == "/snapTrade/login":
            assert body == {"connectionType": "read"}
            return httpx.Response(200, json={"redirectURI": "https://app.snaptrade.com/x"})
        if request.url.path == "/accounts/all":
            base = {"kind": "investment", "status": "open", "display_name": "Robinhood", "net_value": {"amount": 1234.5, "currency": "USD"}}
            return httpx.Response(200, json={"results": [{**base, "id": "a1"}, {**base, "id": "a2", "status": "closed"}, {**base, "id": "a3", "is_paper": True}]})
        if request.url.path == "/accounts/a1/balanceHistory":
            return httpx.Response(403, json={"detail": "Feature not enabled"})
        assert request.url.path == "/accounts/a1/positions/all"
        return httpx.Response(200, json={"results": [{"instrument": {"kind": "stock", "symbol": "AAPL", "description": None}, "units": "2.5", "price": None, "currency": "USD"}]})

    client, _ = app(tmp_path, handler)
    with client as c:
        assert c.post("/api/v1/connections/snaptrade/start", headers=WRITE).json()["url"] == "https://app.snaptrade.com/x"
        for _ in range(2):
            assert c.post("/api/v1/connections/snaptrade/sync", headers=WRITE).status_code == 204
        finance = c.get("/api/v1/finance", headers=READ, params=WINDOW).json()
        assert [(a["title"], a["data"]) for a in finance["accounts"]] == [("Robinhood", {"value": 1234.5})]
        assert [(h["title"], h["data"]) for h in finance["holdings"]] == [("AAPL", {"units": 2.5})]
        # Older iPhone builds show every unknown kind, so finance rows must not appear here.
        assert c.get("/api/v1/imports", headers=READ, params=WINDOW).json() == []


def test_portfolio_history(tmp_path):
    days = lambda n: (datetime.now(timezone.utc) - timedelta(days=n)).date().isoformat()
    now = {"accounts": {"a1": 1200}, "history": [{"date": days(40), "total_value": "1000"}, {"date": days(1), "total_value": "1100.50"}, {"date": days(-1), "total_value": "9999"}]}

    def handler(request):
        if request.url.path == "/accounts/all":
            return httpx.Response(200, json={"results": [{"id": i, "kind": "investment", "display_name": i, "net_value": {"amount": v, "currency": "USD"}} for i, v in now["accounts"].items()]})
        if request.url.path == "/accounts/a1/balanceHistory":
            return httpx.Response(200, json={"history": now["history"], "currency": "USD"})
        return httpx.Response(200, json={"results": [], "history": []})

    client, links = app(tmp_path, handler)
    with client as c:
        portfolio = lambda: c.get("/api/v1/finance", headers=READ, params=WINDOW).json()["portfolio"]
        values = lambda: [p["v"] for p in portfolio()["points"]]
        assert portfolio() is None
        # No start: the account was already linked on SnapTrade's site.
        sync = lambda: c.post("/api/v1/connections/snaptrade/sync", headers=WRITE).status_code
        assert sync() == 204
        assert values() == [1000, 1100.5, 1200] and portfolio()["estimated"] and not portfolio()["mixed"]
        now["accounts"] = {"a1": 1250, "a2": 50}
        assert sync() == 204 and values() == [1000, 1100.5, 1200, 1300]
        now["accounts"] = {"a1": 1250}
        assert sync() == 204 and values()[-1] == 1250, "a closed account stops counting"
        # Old hourly values shrink to one a day.
        with links.store.connect() as db:
            db.executemany("INSERT INTO balances VALUES ('owner','snaptrade','a1',?,?,'USD',0)", [(f"{days(20)}T10:00:00Z", 1), (f"{days(20)}T11:00:00Z", 2)])
        assert sync() == 204 and values()[:2] == [1000, 2]
        assert c.delete("/api/v1/connections/snaptrade", headers=WRITE).status_code == 204 and portfolio() is None


def test_snaptrade_problems_are_explained(tmp_path):
    reply = {"code": 401}
    client, _ = app(tmp_path, lambda request: httpx.Response(reply["code"], json={"detail": "secret detail"}))
    with client as c:
        sync = lambda: c.post("/api/v1/connections/snaptrade/sync", headers=WRITE).json()["detail"]
        assert "SNAPTRADE_CONSUMER_KEY" in sync()
        reply["code"] = 503
        assert "sync again in a few minutes" in sync()


def test_plaid_finishes_link_and_applies_changes(tmp_path):
    linked = {"done": False}
    later = (datetime.now(timezone.utc) + timedelta(hours=1)).isoformat()

    def handler(request):
        body, path = json.loads(request.content), request.url.path
        assert request.url.host == "production.plaid.com" and body["secret"] == "psec"
        if path == "/link/token/create":
            return httpx.Response(200, json={"link_token": "link-1", "hosted_link_url": "https://secure.plaid.com/hl/x"})
        if path == "/link/token/get":
            results = [{"public_token": "public-1", "institution": {"name": "My Bank"}, "accounts": []}] if linked["done"] else []
            return httpx.Response(200, json={"expiration": later, "link_sessions": [{"results": {"item_add_results": results}}]})
        if path == "/item/public_token/exchange":
            return httpx.Response(200, json={"access_token": "bank-access", "item_id": "i"})
        if path == "/item/remove":
            return httpx.Response(200, json={})
        coffee = {"transaction_id": "t1", "amount": 4.5, "date": TODAY, "name": "COFFEE 123", "merchant_name": "Coffee", "pending": True, "iso_currency_code": "USD"}
        pages = {"": {"added": [coffee], "modified": [], "removed": [], "next_cursor": "c1", "has_more": True},
                 "c1": {"added": [{**coffee, "transaction_id": "t2", "pending": False}], "modified": [], "removed": [], "next_cursor": "c2", "has_more": False},
                 "c2": {"added": [], "modified": [{**coffee, "transaction_id": "t2", "pending": False, "amount": 5}], "removed": [{"transaction_id": "t1"}], "next_cursor": "c3", "has_more": False}}
        return httpx.Response(200, json=pages[body["cursor"]])

    client, _ = app(tmp_path, handler)
    with client as c:
        sync = lambda: c.post("/api/v1/connections/plaid/sync", headers=WRITE)
        amounts = lambda: {t["external_id"]: t["data"]["amount"] for t in c.get("/api/v1/finance", headers=READ, params=WINDOW).json()["transactions"]}
        assert c.post("/api/v1/connections/plaid/start", headers=WRITE).json()["url"].startswith("https://secure.plaid.com/")
        assert sync().status_code == 409
        linked["done"] = True
        assert sync().status_code == 204 and amounts() == {"t1": 4.5, "t2": 4.5}
        assert sync().status_code == 204 and amounts() == {"t2": 5}
        assert c.delete("/api/v1/connections/plaid", headers=WRITE).status_code == 204 and amounts() == {}

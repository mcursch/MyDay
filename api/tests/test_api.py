import json
from pathlib import Path

from fastapi.testclient import TestClient

from myday.main import create_app

READ = {"Authorization": "Bearer read-test"}
WRITE = {"Authorization": "Bearer write-test"}


def client(tmp_path: Path) -> TestClient:
    assets = tmp_path / "dist"
    assets.mkdir(exist_ok=True)
    (assets / "index.html").write_text("<h1>MyDay test</h1>")
    (assets / "widget.html").write_text("<html>MyDay widget</html>")
    return TestClient(create_app(db_path=str(tmp_path / "myday.db"), read_token="read-test", write_token="write-test", static_dir=assets))


def test_api_auth_crud_and_persistence(tmp_path):
    with client(tmp_path) as c:
        assert c.get("/health").json() == {"status": "ok"}
        assert "MyDay test" in c.get("/").text
        assert c.get("/api/v1/entries").status_code == 401
        assert c.get("/api/v1/access").status_code == 401
        assert c.get("/api/v1/access", headers=READ).json() == {"can_write": False}
        assert c.get("/api/v1/access", headers=WRITE).json() == {"can_write": True}
        assert c.post("/api/v1/entries", headers=READ, json={"kind": "event", "title": "No"}).status_code == 401
        assert c.post("/api/v1/entries", headers=WRITE, json={"kind": "event", "title": ""}).status_code == 422
        created = c.post("/api/v1/entries", headers=WRITE, json={"kind": "event", "title": "Dentist", "starts_at": "2026-12-31T15:00:00Z"})
        assert created.status_code == 201, created.text
        entry_id = created.json()["id"]
        assert c.post("/api/v1/entries", headers=WRITE, json={"kind": "event", "title": "No timezone", "starts_at": "2026-12-31T15:00:00"}).status_code == 422
        assert c.get("/api/v1/entries", headers=READ).json()[0]["title"] == "Dentist"
        assert c.get(f"/api/v1/entries/{entry_id}", headers=READ).status_code == 200
        assert c.patch(f"/api/v1/entries/{entry_id}", headers=READ, json={"completed": True}).status_code == 401
        updated = c.patch(f"/api/v1/entries/{entry_id}", headers=WRITE, json={"completed": True})
        assert updated.json()["completed"] is True
        assert c.get("/api/v1/today", headers=READ).status_code == 200
        assert c.patch(f"/api/v1/entries/{entry_id}", headers=WRITE, json={"title": None}).status_code == 422
    with client(tmp_path) as c:
        assert c.get(f"/api/v1/entries/{entry_id}", headers=READ).json()["completed"] is True
        assert c.delete(f"/api/v1/entries/{entry_id}", headers=WRITE).status_code == 204
        assert c.get(f"/api/v1/entries/{entry_id}", headers=READ).status_code == 404
    with client(tmp_path) as c:
        assert c.get("/api/v1/entries", headers=READ).json() == []


def test_mcp_authenticated_initialize_and_list(tmp_path):
    with client(tmp_path) as c:
        c.post("/api/v1/entries", headers=WRITE, json={"kind": "journal", "title": "A productive day"})
        headers = {**READ, "Accept": "application/json, text/event-stream", "Content-Type": "application/json"}
        init = {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "myday-test", "version": "0.1"}}}
        assert c.post("/mcp/", headers={k:v for k,v in headers.items() if k != "Authorization"}, json=init).status_code == 401
        assert c.post("/mcp", headers={k:v for k,v in headers.items() if k != "Authorization"}, json=init, follow_redirects=False).status_code == 401
        result = c.post("/mcp/", headers=headers, json=init)
        assert result.status_code == 200, result.text
        assert result.json()["result"]["serverInfo"]["name"] == "MyDay"
        unslashed = c.post("/mcp", headers=headers, json=init, follow_redirects=False)
        assert unslashed.status_code == 200, unslashed.text
        for key_headers in (
            {"Authorization": "bearer read-test"},
            {"Authorization": "read-test"},
            {"Authorization": "ApiKey read-test"},
            {"api-key": "read-test"},
        ):
            alternative = c.post("/mcp", headers={**key_headers, "Accept": "application/json, text/event-stream"}, json=init, follow_redirects=False)
            assert alternative.status_code == 200, alternative.text
        assert c.post("/mcp", headers={"Authorization": "bearer wrong-test"}, json=init, follow_redirects=False).status_code == 401
        assert c.get("/api/v1/entries", headers={"Authorization": "read-test"}).status_code == 401
        assert c.get("/api/v1/entries", headers={"api-key": "read-test"}).status_code == 401
        tools = c.post("/mcp/", headers=headers, json={"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}})
        assert tools.status_code == 200, tools.text
        tool_list = tools.json()["result"]["tools"]
        assert {t["name"] for t in tool_list} >= {"today_summary", "list_entries", "show_myday"}
        assert all(t["annotations"]["readOnlyHint"] is True for t in tool_list)
        widget_tool = next(t for t in tool_list if t["name"] == "show_myday")
        assert widget_tool["_meta"]["ui"]["resourceUri"] == "ui://myday/dashboard.html"
        resource = c.post("/mcp/", headers=headers, json={"jsonrpc": "2.0", "id": 4, "method": "resources/read", "params": {"uri": "ui://myday/dashboard.html"}})
        assert resource.status_code == 200, resource.text
        assert "MyDay widget" in json.dumps(resource.json())
        widget = c.post("/mcp/", headers=headers, json={"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "show_myday", "arguments": {}}})
        assert widget.status_code == 200, widget.text
        assert "A productive day" in json.dumps(widget.json())
        call = c.post("/mcp/", headers=headers, json={"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "list_entries", "arguments": {"kind": "journal"}}})
        assert call.status_code == 200, call.text
        assert "A productive day" in json.dumps(call.json())

def test_entries_can_be_paged_without_duplicates(tmp_path):
    with client(tmp_path) as c:
        for title in ("First", "Second", "Third"):
            assert c.post("/api/v1/entries", headers=WRITE, json={"kind": "journal", "title": title}).status_code == 201
        pages = [c.get(f"/api/v1/entries?limit=2&offset={offset}", headers=READ).json() for offset in (0, 2, 4)]
        assert [len(page) for page in pages] == [2, 1, 0]
        ids = [entry["id"] for page in pages for entry in page]
        assert len(ids) == len(set(ids)) == 3
        assert c.get("/api/v1/entries?offset=-1", headers=READ).status_code == 422


def test_expense_crud_auth_and_validation(tmp_path):
    url = "/api/v1/expenses"
    lunch = {"title": "Lunch", "amount_cents": 1250, "category": "Dining", "spent_on": "2026-12-31"}
    with client(tmp_path) as c:
        assert c.get(url).status_code == 401
        assert c.post(url, headers=READ, json=lunch).status_code == 401
        for bad in ({"amount_cents": 0}, {"amount_cents": -5}, {"amount_cents": 12.5}, {"title": ""}, {"spent_on": "nope"}):
            assert c.post(url, headers=WRITE, json={**lunch, **bad}).status_code == 422, bad
        created = c.post(url, headers=WRITE, json=lunch)
        assert created.status_code == 201, created.text
        expense = created.json()
        assert {k: expense[k] for k in lunch} == lunch and expense["notes"] == ""
        item = f"{url}/{expense['id']}"
        assert c.patch(item, headers=READ, json={"amount_cents": 1}).status_code == 401
        assert c.patch(item, headers=WRITE, json={"amount_cents": None}).status_code == 422
        updated = c.patch(item, headers=WRITE, json={"amount_cents": 1399, "spent_on": "2026-12-30"}).json()
        assert (updated["amount_cents"], updated["spent_on"], updated["title"]) == (1399, "2026-12-30", "Lunch")
        # Released iPhone builds reject unknown entry kinds, so expenses must stay out of entries.
        assert c.get("/api/v1/entries", headers=READ).json() == []
    with client(tmp_path) as c:
        assert c.get(url, headers=READ).json() == [updated]
        assert c.delete(item, headers=READ).status_code == 401
        assert c.delete(item, headers=WRITE).status_code == 204
        assert c.get(item, headers=READ).status_code == 404
        assert c.patch(item, headers=WRITE, json={"title": "x"}).status_code == 404
        assert c.delete(item, headers=WRITE).status_code == 404


def test_import_snapshots_replace_their_window_and_stay_out_of_mcp(tmp_path):
    url = "/api/v1/imports"
    window = {"first_day": "2026-12-01", "last_day": "2026-12-31"}
    run = {"external_id": "run-1", "kind": "workout", "title": "Secret run", "day": "2026-12-30",
           "starts_at": "2026-12-30T12:00:00Z", "data": {"minutes": 31.5}}
    old = {"external_id": "old", "kind": "workout", "title": "Old", "day": "2026-11-02"}
    with client(tmp_path) as c:
        assert c.get(url, params=window).status_code == 401
        assert c.put(f"{url}/apple_health", headers=READ, json={**window, "items": []}).status_code == 401
        assert c.put(f"{url}/oura", headers=WRITE, json={**window, "items": []}).status_code == 422
        assert c.put(f"{url}/apple_health", headers=WRITE, json={**window, "items": [old]}).status_code == 422
        put = lambda source, days, items: c.put(f"{url}/{source}", headers=WRITE, json={**days, "items": items}).status_code
        november = {"first_day": "2026-11-01", "last_day": "2026-11-30"}
        everything = {"first_day": "2026-01-01", "last_day": "2026-12-31"}
        ids = lambda: [i["external_id"] for i in c.get(url, headers=READ, params=everything).json()]
        assert put("apple_health", november, [old]) == 204
        assert put("apple_health", window, [run]) == put("apple_health", window, [run]) == 204
        assert put("apple_calendar", window, [{**run, "external_id": "meeting", "kind": "event"}]) == 204
        assert sorted(ids()) == ["meeting", "old", "run-1"]
        assert c.get(url, headers=READ, params=window).json()[1]["data"] == {"minutes": 31.5}
        headers = {**READ, "Accept": "application/json, text/event-stream"}
        for tool in ("list_entries", "show_myday", "today_summary"):
            reply = c.post("/mcp/", headers=headers, json={"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": tool, "arguments": {}}})
            assert reply.status_code == 200 and "Secret run" not in reply.text
        assert put("apple_health", window, []) == 204
        assert sorted(ids()) == ["meeting", "old"]
        assert c.delete(f"{url}/apple_health", headers=WRITE).status_code == 204
        assert ids() == ["meeting"]


def test_workout_exercises(tmp_path):
    url = "/api/v1/entries"
    bench = {"name": "Bench press", "type": "strength", "unit": "lb", "sets": [{"reps": 10, "weight": 135}, {"reps": 8, "weight": 137.5}]}
    run = {"name": "Run", "type": "cardio", "unit": "mi", "sets": [{"seconds": 1800, "distance": 3.1}]}
    full = lambda **s: {"reps": None, "weight": None, "seconds": None, "distance": None, **s}
    with client(tmp_path) as c:
        add = lambda **body: c.post(url, headers=WRITE, json={"kind": "workout", "title": "Push", **body})
        created = add(exercises=[bench, run])
        assert created.status_code == 201, created.text
        workout = created.json()
        assert workout["exercises"][0]["sets"] == [full(reps=10, weight=135), full(reps=8, weight=137.5)]
        assert add().json()["exercises"] == []
        for bad in ({"sets": []}, {"sets": [{"weight": 5}]}, {"unit": "mi"}, {"type": "timed"}, {"name": ""}, {"sets": [{"reps": 0}]}):
            assert add(exercises=[{**bench, **bad}]).status_code == 422, bad
        event = c.post(url, headers=WRITE, json={"kind": "event", "title": "E"}).json()
        assert add(kind="event", exercises=[bench]).status_code == 422
        patch = lambda entry, **body: c.patch(f"{url}/{entry['id']}", headers=WRITE, json=body)
        assert patch(event, exercises=[bench]).status_code == 422
        assert patch(workout, exercises=None).status_code == 422
        assert patch(workout, completed=True).json()["exercises"] == workout["exercises"]
        assert patch(workout, exercises=[run], title="Cardio").json()["exercises"] == [{**run, "sets": [full(seconds=1800, distance=3.1)]}]
    with client(tmp_path) as c:
        assert c.get(f"{url}/{workout['id']}", headers=READ).json()["exercises"][0]["name"] == "Run"

"""Same-origin REST frontend and authenticated remote MCP endpoint."""
from __future__ import annotations

import asyncio
import hmac
import logging
import os
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Literal

from fastapi import FastAPI, HTTPException, Query, Request
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from mcp.server import MCPServer
from mcp.server.transport_security import TransportSecuritySettings
from pydantic import BaseModel, Field, field_validator, model_validator

from .connectors import Connections, ConnectorError
from .store import Store, combine_sources

Kind = Literal["event", "workout", "journal"]
# Sources a phone may upload. Server-side connectors write through Store instead.
DeviceSource = Literal["apple_health", "apple_calendar"]
Provider = Literal["oura", "snaptrade", "plaid"]
SYNC_SECONDS = 3600
logger = logging.getLogger("myday.auth")


class EntryCreate(BaseModel):
    kind: Kind
    title: str = Field(min_length=1, max_length=200)
    details: str = Field(default="", max_length=10000)
    starts_at: datetime | None = None

    @field_validator("starts_at")
    @classmethod
    def require_timezone(cls, value):
        if value is not None and value.tzinfo is None:
            raise ValueError("starts_at must include a timezone")
        return value.astimezone(timezone.utc) if value is not None else None


class EntryUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=200)
    details: str | None = Field(default=None, max_length=10000)
    starts_at: datetime | None = None
    completed: bool | None = None

    @field_validator("starts_at")
    @classmethod
    def require_timezone(cls, value):
        return EntryCreate.require_timezone(value)

    @field_validator("title", "details", "completed")
    @classmethod
    def non_null_fields(cls, value):
        if value is None:
            raise ValueError("This field cannot be null")
        return value


class ExpenseCreate(BaseModel):
    """Money is whole cents and spent_on is a plain calendar date, so neither rounds nor shifts."""
    title: str = Field(min_length=1, max_length=200)
    amount_cents: int = Field(gt=0, le=10_000_000_000)
    category: str = Field(default="Other", min_length=1, max_length=50)
    spent_on: date
    notes: str = Field(default="", max_length=10000)


class ExpenseUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=1, max_length=200)
    amount_cents: int | None = Field(default=None, gt=0, le=10_000_000_000)
    category: str | None = Field(default=None, min_length=1, max_length=50)
    spent_on: date | None = None
    notes: str | None = Field(default=None, max_length=10000)

    @field_validator("*")
    @classmethod
    def non_null_fields(cls, value):
        if value is None:
            raise ValueError("This field cannot be null")
        return value


class ImportItem(BaseModel):
    external_id: str = Field(min_length=1, max_length=400)
    kind: Literal["event", "workout", "health"]
    title: str = Field(max_length=500)
    detail: str = Field(default="", max_length=1000)
    day: date
    starts_at: datetime | None = None
    ends_at: datetime | None = None
    all_day: bool = False
    data: dict[str, float] = Field(default_factory=dict, max_length=30)

    @field_validator("starts_at", "ends_at")
    @classmethod
    def require_timezone(cls, value):
        return EntryCreate.require_timezone(value)


class ImportSnapshot(BaseModel):
    first_day: date
    last_day: date
    items: list[ImportItem] = Field(max_length=5000)

    @model_validator(mode="after")
    def items_inside_window(self):
        if self.first_day > self.last_day or any(not self.first_day <= i.day <= self.last_day for i in self.items):
            raise ValueError("Every item must fall between first_day and last_day")
        return self


def create_app(
    *, db_path: str | None = None, read_token: str | None = None,
    write_token: str | None = None, static_dir: str | Path | None = None,
    public_host: str | None = None, connections: Connections | None = None,
) -> FastAPI:
    read_token = read_token if read_token is not None else os.getenv("MYDAY_READ_TOKEN", "")
    write_token = write_token if write_token is not None else os.getenv("MYDAY_WRITE_TOKEN", "")
    db_path = db_path or os.getenv("MYDAY_DB", str(Path(__file__).resolve().parents[1] / "myday-dev.db"))
    public_host = public_host if public_host is not None else os.getenv("MYDAY_PUBLIC_HOST", "")
    assets = Path(static_dir) if static_dir is not None else Path(os.getenv("MYDAY_STATIC_DIR", str(Path(__file__).resolve().parents[2] / "MyDay" / "dist")))
    store = Store(db_path)
    connections = connections or Connections(store, public_host=public_host)
    mcp = MCPServer("MyDay", instructions="Read the user's MyDay events, workouts, and journal entries. Do not infer missing records.")

    @mcp.tool()
    def list_entries(kind: Kind | None = None, limit: int = 30) -> list[dict]:
        """List MyDay entries (event, workout, or journal). Read only."""
        return store.list(kind=kind, limit=max(1, min(limit, 100)))

    @mcp.tool()
    def today_summary() -> dict:
        """List today's MyDay events and workouts in UTC. Read only."""
        today = datetime.now(timezone.utc).date().isoformat()
        entries = [e for e in store.list(limit=200) if e["kind"] in ("event", "workout") and e["starts_at"] and e["starts_at"][:10] == today]
        return {"date_utc": today, "entries": entries}

    widget_uri = "ui://myday/dashboard.html"

    @mcp.tool(meta={"ui": {"resourceUri": widget_uri}})
    def show_myday() -> dict:
        """Open the interactive MyDay dashboard inside Claude. Read only."""
        return {"entries": store.list(limit=100)}

    @mcp.resource(widget_uri, mime_type="text/html;profile=mcp-app")
    def myday_widget() -> str:
        """Self-contained dashboard HTML for the MCP Apps host sandbox."""
        return (assets / "widget.html").read_text(encoding="utf-8")

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        if not read_token or not write_token or hmac.compare_digest(read_token, write_token):
            raise RuntimeError("Set distinct MYDAY_READ_TOKEN and MYDAY_WRITE_TOKEN before starting MyDay")

        async def sync_forever():
            while True:
                await asyncio.sleep(SYNC_SECONDS)
                try:
                    await asyncio.to_thread(connections.sync_all)
                except Exception as problem:
                    logging.getLogger("myday.connectors").error("Scheduled sync failed: %s", type(problem).__name__)

        task = asyncio.create_task(sync_forever())
        try:
            async with mcp.session_manager.run():
                yield
        finally:
            task.cancel()

    app = FastAPI(title="MyDay API", version="0.1.0", lifespan=lifespan)

    @app.middleware("http")
    async def authorize(request: Request, call_next):
        path = request.url.path
        # Some MCP clients normalize the configured URL by removing its final
        # slash. Starlette otherwise returns 405 for POST /mcp, even though
        # POST /mcp/ is the working endpoint. Serve both without a redirect.
        if path == "/mcp":
            request.scope["path"] = "/mcp/"
            request.scope["raw_path"] = b"/mcp/"
        if path.startswith("/api/v1/") or path in ("/mcp", "/mcp/") or path.startswith("/mcp/"):
            supplied = request.headers.get("authorization", "")
            scheme, separator, credential = supplied.partition(" ")
            bearer_token = credential if separator and scheme.casefold() == "bearer" else ""
            mcp_path = path.startswith("/mcp")
            # A valid read/write token is required regardless of how the client
            # labels the Authorization scheme. Claude's API-key UI may send the
            # value unprefixed or via the api-key header; only MCP is lenient.
            candidates = [bearer_token]
            if mcp_path:
                candidates.extend([supplied if not separator else credential, request.headers.get("api-key", "")])
            allowed = (write_token,) if path.startswith("/api/v1/") and request.method not in ("GET", "HEAD") else (read_token, write_token)
            if not any(hmac.compare_digest(candidate, token) for token in allowed for candidate in candidates if candidate and token):
                if mcp_path:
                    state = "absent" if not supplied and not request.headers.get("api-key") else "invalid_bearer" if scheme.casefold() == "bearer" else "unrecognized_key"
                    logger.warning("MCP authentication rejected: path=%s header=%s", path, state)
                return JSONResponse({"detail": "Unauthorized"}, status_code=401, headers={"WWW-Authenticate": "Bearer"})
        return await call_next(request)

    @app.get("/health")
    def health():
        return {"status": "ok"}

    @app.get("/api/v1/entries")
    def get_entries(kind: Kind | None = None, limit: int = Query(default=100, ge=1, le=200),
                    offset: int = Query(default=0, ge=0)):
        return store.list(kind, limit, offset)

    @app.get("/api/v1/access")
    def get_access(request: Request):
        """Let clients distinguish write access from a read-only MCP token."""
        return {"can_write": hmac.compare_digest(request.headers.get("authorization", ""), "Bearer " + write_token)}

    @app.get("/api/v1/entries/{entry_id}")
    def get_entry(entry_id: str):
        entry = store.get(entry_id)
        if not entry:
            raise HTTPException(404, "Entry not found")
        return entry

    @app.post("/api/v1/entries", status_code=201)
    def create_entry(entry: EntryCreate):
        payload = entry.model_dump(mode="json")
        return store.create(payload)

    @app.patch("/api/v1/entries/{entry_id}")
    def update_entry(entry_id: str, entry: EntryUpdate):
        payload = entry.model_dump(mode="json", exclude_unset=True)
        result = store.update(entry_id, payload)
        if not result:
            raise HTTPException(404, "Entry not found")
        return result

    @app.delete("/api/v1/entries/{entry_id}", status_code=204)
    def delete_entry(entry_id: str):
        if not store.delete(entry_id):
            raise HTTPException(404, "Entry not found")

    @app.get("/api/v1/expenses")
    def get_expenses(limit: int = Query(default=100, ge=1, le=200), offset: int = Query(default=0, ge=0)):
        return store.list_expenses(limit, offset)

    @app.get("/api/v1/expenses/{expense_id}")
    def get_expense(expense_id: str):
        expense = store.get_expense(expense_id)
        if not expense:
            raise HTTPException(404, "Expense not found")
        return expense

    @app.post("/api/v1/expenses", status_code=201)
    def create_expense(expense: ExpenseCreate):
        return store.create_expense(expense.model_dump(mode="json"))

    @app.patch("/api/v1/expenses/{expense_id}")
    def update_expense(expense_id: str, expense: ExpenseUpdate):
        result = store.update_expense(expense_id, expense.model_dump(mode="json", exclude_unset=True))
        if not result:
            raise HTTPException(404, "Expense not found")
        return result

    @app.delete("/api/v1/expenses/{expense_id}", status_code=204)
    def delete_expense(expense_id: str):
        if not store.delete_expense(expense_id):
            raise HTTPException(404, "Expense not found")

    # Imports are deliberately absent from the MCP tools: some providers (Oura, Strava)
    # forbid giving their API data to AI models, and calendars contain other people's details.
    @app.get("/api/v1/imports")
    def get_imports(first_day: date, last_day: date):
        return combine_sources(store.list_imports(first_day.isoformat(), last_day.isoformat(), ("event", "workout", "health")))

    @app.get("/api/v1/finance")
    def get_finance(first_day: date, last_day: date):
        """Balances and holdings are current; transactions are limited to the requested days."""
        return {"accounts": store.list_imports("0001-01-01", "9999-12-31", ("account",)),
                "holdings": store.list_imports("0001-01-01", "9999-12-31", ("holding",)),
                "transactions": store.list_imports(first_day.isoformat(), last_day.isoformat(), ("transaction",))[::-1]}

    @app.get("/api/v1/connections")
    def get_connections():
        return connections.status()

    @app.post("/api/v1/connections/{provider}/start")
    def start_connection(provider: Provider):
        try:
            return {"url": connections.start(provider)}
        except ConnectorError as problem:
            raise HTTPException(409, str(problem)) from None

    @app.post("/api/v1/connections/{provider}/sync", status_code=204)
    def sync_connection(provider: Provider):
        error = connections.sync(provider)
        if error:
            raise HTTPException(409, error)

    @app.delete("/api/v1/connections/{provider}", status_code=204)
    def delete_connection(provider: Provider):
        connections.disconnect(provider)

    # Public by necessity: the browser arrives from Oura without a MyDay token. The
    # single-use state issued to an authenticated request is what authorizes it.
    @app.get("/connect/oura/callback", include_in_schema=False)
    def oura_callback(state: str = "", code: str = ""):
        try:
            if not code:
                raise ConnectorError("Oura sign-in was cancelled.")
            connections.finish_oura(state, code)
            message, status = "Oura is connected. You can close this page and return to MyDay.", 200
        except ConnectorError as problem:
            message, status = str(problem), 400
        return HTMLResponse(f"<!doctype html><meta name=viewport content='width=device-width'><title>MyDay</title><p style='font:18px system-ui;margin:3rem'>{message}</p>",
                            status, headers={"Referrer-Policy": "no-referrer", "Cache-Control": "no-store"})

    @app.put("/api/v1/imports/{source}", status_code=204)
    def put_imports(source: DeviceSource, snapshot: ImportSnapshot):
        body = snapshot.model_dump(mode="json")
        store.replace_imports(source, body["first_day"], body["last_day"], body["items"])

    @app.delete("/api/v1/imports/{source}", status_code=204)
    def delete_imports(source: DeviceSource):
        store.delete_imports(source)

    @app.get("/api/v1/today")
    def get_today():
        today = datetime.now(timezone.utc).date().isoformat()
        entries = [e for e in store.list(limit=200) if e["kind"] in ("event", "workout") and e["starts_at"] and e["starts_at"][:10] == today]
        return {"date_utc": today, "entries": entries}

    hosts = ["localhost:*", "127.0.0.1:*", "testserver"]
    if public_host:
        hosts.extend([public_host, f"{public_host}:443"])
    app.mount("/mcp", mcp.streamable_http_app(
        streamable_http_path="/", stateless_http=True, json_response=True,
        transport_security=TransportSecuritySettings(allowed_hosts=hosts),
    ))

    if (assets / "assets").is_dir():
        app.mount("/assets", StaticFiles(directory=assets / "assets"), name="assets")

    @app.get("/{path:path}", include_in_schema=False)
    def frontend(path: str):
        if path.startswith(("api/", "mcp")) or path in ("docs", "openapi.json"):
            raise HTTPException(404)
        file = assets / "index.html"
        if not file.is_file():
            raise HTTPException(404, "Frontend not built yet")
        return FileResponse(file, headers={"Cache-Control": "no-store"})

    return app


app = create_app()

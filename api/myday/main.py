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
from typing import Annotated, Literal

from fastapi import Depends, FastAPI, HTTPException, Query, Request, Response
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from mcp.server import MCPServer
from mcp.server.transport_security import TransportSecuritySettings
from mcp.types import ToolAnnotations
from pydantic import BaseModel, Field, field_validator, model_validator

from .auth import IDLE_DAYS, Auth, TooManyAttempts, hash_password, token_hash
from .connectors import Connections, ConnectorError
from . import strength
from .store import OWNER, Store, combine_sources

Kind = Literal["event", "workout", "journal"]
# Sources a phone may upload. Server-side connectors write through Store instead.
DeviceSource = Literal["apple_health", "apple_calendar"]
Provider = Literal["oura", "snaptrade", "plaid"]
SYNC_SECONDS = 3600
# The __Host- prefix makes browsers refuse it unless it is Secure and for this exact host.
COOKIE = "__Host-myday"
PUBLIC_API = ("/api/v1/auth/session", "/api/v1/auth/login", "/api/v1/auth/setup")
logger = logging.getLogger("myday.auth")


class ExerciseSet(BaseModel):
    reps: int | None = Field(default=None, ge=1, le=1000)
    weight: float | None = Field(default=None, ge=0, le=5000)
    seconds: int | None = Field(default=None, ge=1, le=172_800)
    distance: float | None = Field(default=None, gt=0, le=1000)


class Exercise(BaseModel):
    """Strength sets need reps (weight is optional for bodyweight); timed and cardio sets need seconds."""
    name: str = Field(min_length=1, max_length=100)
    type: Literal["strength", "timed", "cardio"]
    unit: Literal["lb", "kg", "mi", "km"]
    sets: list[ExerciseSet] = Field(min_length=1, max_length=50)

    @model_validator(mode="after")
    def sets_match_type(self):
        if self.unit not in (("mi", "km") if self.type == "cardio" else ("lb", "kg")):
            raise ValueError("Cardio uses mi or km; other exercises use lb or kg")
        if any((s.reps if self.type == "strength" else s.seconds) is None for s in self.sets):
            raise ValueError("Strength sets need reps; timed and cardio sets need seconds")
        return self


class EntryCreate(BaseModel):
    kind: Kind
    title: str = Field(min_length=1, max_length=200)
    details: str = Field(default="", max_length=10000)
    starts_at: datetime | None = None
    exercises: list[Exercise] = Field(default_factory=list, max_length=50)

    @model_validator(mode="after")
    def only_workouts_have_exercises(self):
        if self.exercises and self.kind != "workout":
            raise ValueError("Only workouts can have exercises")
        return self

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
    exercises: list[Exercise] | None = Field(default=None, max_length=50)

    @field_validator("starts_at")
    @classmethod
    def require_timezone(cls, value):
        return EntryCreate.require_timezone(value)

    @field_validator("title", "details", "completed", "exercises")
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


class Habit(BaseModel):
    title: str = Field(min_length=1, max_length=60)
    icon: Literal["water", "gym", "sleep", "sun", "leaf", "work", "savings", "book", "heart", "star"] = "star"
    unit: Literal["once", "glasses", "min", "hours", "pages", "times"] = "once"
    target: float = Field(default=1, gt=0, le=10000, allow_inf_nan=False)

    @model_validator(mode="after")
    def once_means_one(self):
        if self.unit == "once":
            self.target = 1
        return self


class HabitDay(BaseModel):
    amount: float = Field(ge=0, le=10000, allow_inf_nan=False)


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


class StrengthProfile(BaseModel):
    bodyweight: float = Field(ge=20, le=1000)
    unit: Literal["lb", "kg"]
    standard: Literal["men", "women"]

    @model_validator(mode="after")
    def plausible(self):
        if not 20 <= self.kg <= 400:
            raise ValueError("Enter a bodyweight between 20 and 400 kg")
        return self

    @property
    def kg(self) -> float:
        return self.bodyweight * (strength.LB if self.unit == "lb" else 1)


class LiftMax(BaseModel):
    """The best known set, such as 225 lb for 2. Bodyweight lifts need only reps; weight is what was added."""
    weight: float | None = Field(default=None, gt=0, le=5000)
    reps: int = Field(default=1, ge=1, le=1000)
    unit: Literal["lb", "kg"]


class Login(BaseModel):
    username: str = Field(min_length=1, max_length=100)
    password: str = Field(min_length=1, max_length=200)
    client: Literal["web", "ios"] = "web"


class Setup(BaseModel):
    setup_code: str = Field(max_length=500)
    username: str = Field(min_length=3, max_length=100)
    password: str = Field(min_length=12, max_length=200)
    client: Literal["web", "ios"] = "web"


class PasswordChange(BaseModel):
    current: str = Field(max_length=200)
    new: str = Field(min_length=12, max_length=200)


def current_user(request: Request) -> str:
    return request.state.user_id


User = Annotated[str, Depends(current_user)]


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
    auth = Auth(store)
    mcp = MCPServer("MyDay", instructions="Read the user's MyDay events, workouts, and journal entries. Do not infer missing records.")
    # Lets Claude and its phone widgets load data without asking for a tap each time.
    read_only = ToolAnnotations(readOnlyHint=True, openWorldHint=False)

    @mcp.tool(annotations=read_only)
    def list_entries(kind: Kind | None = None, limit: int = 30) -> list[dict]:
        """List MyDay entries (event, workout, or journal). Read only."""
        return store.list(kind=kind, limit=max(1, min(limit, 100)))

    @mcp.tool(annotations=read_only)
    def today_summary() -> dict:
        """List today's MyDay events and workouts in UTC. Read only."""
        today = datetime.now(timezone.utc).date().isoformat()
        entries = [e for e in store.list(limit=200) if e["kind"] in ("event", "workout") and e["starts_at"] and e["starts_at"][:10] == today]
        return {"date_utc": today, "entries": entries}

    widget_uri = "ui://myday/dashboard.html"

    @mcp.tool(annotations=read_only, meta={"ui": {"resourceUri": widget_uri}})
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
        # A custom header cannot be sent cross-site without CORS, which this API never grants.
        # SameSite alone is not enough: other apps share this server's parent domain.
        if path.startswith("/api/v1/") and request.method not in ("GET", "HEAD") and not request.headers.get("authorization") and request.headers.get("x-myday") != "1":
            return JSONResponse({"detail": "Unauthorized"}, status_code=401)
        if path in PUBLIC_API:
            return await call_next(request)
        if path.startswith("/api/v1/") or path in ("/mcp", "/mcp/") or path.startswith("/mcp/"):
            supplied = request.headers.get("authorization", "")
            scheme, separator, credential = supplied.partition(" ")
            bearer_token = credential if separator and scheme.casefold() == "bearer" else ""
            mcp_path = path.startswith("/mcp")
            # A valid read/write token is required regardless of how the client
            # labels the Authorization scheme. Claude's API-key UI may send the
            # value unprefixed or via the api-key header; only MCP is lenient.
            candidates = [bearer_token]
            request.state.user_id = OWNER
            accounts_exist = await run_in_threadpool(store.has_users)
            if not mcp_path:
                user = await run_in_threadpool(auth.session_user, bearer_token or request.cookies.get(COOKIE, ""))
                if user:
                    request.state.user_id = user
                    return await call_next(request)
                if accounts_exist:
                    return JSONResponse({"detail": "Sign in to MyDay"}, status_code=401, headers={"WWW-Authenticate": "Bearer"})
            if mcp_path:
                candidates.extend([supplied if not separator else credential, request.headers.get("api-key", "")])
            # Shared tokens open the API only until the first account exists. After that the
            # write token is retired and the read token works for Claude's connector alone.
            if mcp_path and accounts_exist:
                allowed = (read_token,)
            else:
                allowed = (write_token,) if not mcp_path and request.method not in ("GET", "HEAD") else (read_token, write_token)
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
    def get_entries(user: User, kind: Kind | None = None, limit: int = Query(default=100, ge=1, le=200),
                    offset: int = Query(default=0, ge=0)):
        return store.list(kind, limit, offset, user)

    @app.get("/api/v1/access")
    def get_access(request: Request):
        """Let clients distinguish write access from a read-only MCP token."""
        return {"can_write": store.has_users() or hmac.compare_digest(request.headers.get("authorization", ""), "Bearer " + write_token)}

    def signed_in(response: Response, user_id: str, client: str):
        token = auth.open_session(user_id, client)
        if client == "ios":
            return {"token": token}
        response.set_cookie(COOKIE, token, max_age=IDLE_DAYS * 86400, path="/", secure=True, httponly=True, samesite="strict")
        return {"token": None}

    @app.get("/api/v1/auth/session")
    def get_session(request: Request):
        # The iPhone sends its session as a bearer token. Anything else there is simply not a session.
        bearer = request.headers.get("authorization", "").removeprefix("Bearer ")
        user_id = auth.session_user(bearer or request.cookies.get(COOKIE, ""))
        return {"username": store.get_user(user_id)["username"] if user_id else None, "setup_required": not store.has_users()}

    @app.post("/api/v1/auth/setup")
    def setup(body: Setup, response: Response):
        """Create the one account, proving server ownership with the write token."""
        if store.has_users():
            raise HTTPException(409, "An account already exists. Sign in instead.")
        try:
            valid = auth.attempt("setup", lambda: hmac.compare_digest(body.setup_code.strip().encode(), write_token.encode()))
        except TooManyAttempts:
            raise HTTPException(429, "Too many attempts. Wait 15 minutes.") from None
        if not valid:
            raise HTTPException(403, "That setup code is not correct")
        name = body.username.strip().casefold()
        if len(name) < 3:
            raise HTTPException(422, "Choose a longer username")
        if not store.create_first_user(name, hash_password(body.password)):
            raise HTTPException(409, "An account already exists. Sign in instead.")
        return signed_in(response, OWNER, body.client)

    @app.post("/api/v1/auth/login")
    def login(body: Login, response: Response):
        if not store.has_users():
            raise HTTPException(409, "Create your account first")
        try:
            user = auth.login(body.username, body.password)
        except TooManyAttempts:
            raise HTTPException(429, "Too many attempts. Wait 15 minutes.") from None
        if not user:
            raise HTTPException(403, "Wrong username or password")
        return signed_in(response, user["id"], body.client)

    @app.post("/api/v1/auth/logout", status_code=204)
    def logout(request: Request, response: Response):
        token = request.headers.get("authorization", "").partition(" ")[2] or request.cookies.get(COOKIE, "")
        store.delete_session(token_hash(token))
        response.delete_cookie(COOKIE, path="/", secure=True, httponly=True, samesite="strict")

    @app.post("/api/v1/auth/password")
    def change_password(body: PasswordChange, user_id: User, response: Response):
        user = store.get_user(user_id)
        if not user:
            raise HTTPException(409, "Create your account first")
        try:
            valid = auth.login(user["username"], body.current)
        except TooManyAttempts:
            raise HTTPException(429, "Too many attempts. Wait 15 minutes.") from None
        if not valid:
            raise HTTPException(403, "Your current password is not correct")
        store.set_password(user_id, hash_password(body.new))
        return signed_in(response, user_id, "web")

    @app.get("/api/v1/entries/{entry_id}")
    def get_entry(entry_id: str, user: User):
        entry = store.get(entry_id, user)
        if not entry:
            raise HTTPException(404, "Entry not found")
        return entry

    @app.post("/api/v1/entries", status_code=201)
    def create_entry(entry: EntryCreate, user: User):
        payload = entry.model_dump(mode="json")
        return store.create(payload, user)

    @app.patch("/api/v1/entries/{entry_id}")
    def update_entry(entry_id: str, entry: EntryUpdate, user: User):
        payload = entry.model_dump(mode="json", exclude_unset=True)
        if "exercises" in payload:
            # Keep every set field present even when the client omitted the empty ones.
            payload["exercises"] = [e.model_dump(mode="json") for e in entry.exercises]
            existing = store.get(entry_id, user)
            if existing and existing["kind"] != "workout" and payload["exercises"]:
                raise HTTPException(422, "Only workouts can have exercises")
        result = store.update(entry_id, payload, user)
        if not result:
            raise HTTPException(404, "Entry not found")
        return result

    @app.delete("/api/v1/entries/{entry_id}", status_code=204)
    def delete_entry(entry_id: str, user: User):
        if not store.delete(entry_id, user):
            raise HTTPException(404, "Entry not found")

    @app.get("/api/v1/expenses")
    def get_expenses(user: User, limit: int = Query(default=100, ge=1, le=200), offset: int = Query(default=0, ge=0)):
        return store.list_expenses(limit, offset, user)

    @app.get("/api/v1/expenses/{expense_id}")
    def get_expense(expense_id: str, user: User):
        expense = store.get_expense(expense_id, user)
        if not expense:
            raise HTTPException(404, "Expense not found")
        return expense

    @app.post("/api/v1/expenses", status_code=201)
    def create_expense(expense: ExpenseCreate, user: User):
        return store.create_expense(expense.model_dump(mode="json"), user)

    @app.patch("/api/v1/expenses/{expense_id}")
    def update_expense(expense_id: str, expense: ExpenseUpdate, user: User):
        result = store.update_expense(expense_id, expense.model_dump(mode="json", exclude_unset=True), user)
        if not result:
            raise HTTPException(404, "Expense not found")
        return result

    @app.delete("/api/v1/expenses/{expense_id}", status_code=204)
    def delete_expense(expense_id: str, user: User):
        if not store.delete_expense(expense_id, user):
            raise HTTPException(404, "Expense not found")

    @app.get("/api/v1/habits")
    def get_habits(user: User, today: date, days: Annotated[int, Query(ge=7, le=371)] = 7):
        """`today` comes from the client because the server does not know the user's time zone."""
        return store.list_habits(today, user, days)

    @app.post("/api/v1/habits", status_code=201)
    def create_habit(habit: Habit, user: User):
        return store.create_habit(habit.model_dump(), user)

    @app.put("/api/v1/habits/{habit_id}", status_code=204)
    def update_habit(habit_id: str, habit: Habit, user: User):
        if not store.update_habit(habit_id, habit.model_dump(), user):
            raise HTTPException(404, "Habit not found")

    @app.put("/api/v1/habits/{habit_id}/days/{day}", status_code=204)
    def log_habit(habit_id: str, day: date, body: HabitDay, user: User):
        if not store.log_habit(habit_id, day.isoformat(), body.amount, user):
            raise HTTPException(404, "Habit not found")

    @app.delete("/api/v1/habits/{habit_id}", status_code=204)
    def delete_habit(habit_id: str, user: User):
        if not store.delete_habit(habit_id, user):
            raise HTTPException(404, "Habit not found")

    # Imports are deliberately absent from the MCP tools: some providers (Oura, Strava)
    # forbid giving their API data to AI models, and calendars contain other people's details.
    @app.get("/api/v1/imports")
    def get_imports(first_day: date, last_day: date, user: User):
        return combine_sources(store.list_imports(first_day.isoformat(), last_day.isoformat(), ("event", "workout", "health"), user))

    @app.get("/api/v1/strength")
    def get_strength(user: User):
        standard, weights = store.strength_profile(user)
        return strength.report(store.list("workout", -1, 0, user), weights, standard, datetime.now(timezone.utc).date().isoformat(), store.list_maxes(user))

    @app.put("/api/v1/strength/profile")
    def put_strength_profile(profile: StrengthProfile, user: User):
        store.save_strength_profile(profile.standard, profile.kg, profile.unit, datetime.now(timezone.utc).date().isoformat(), user)
        return get_strength(user)

    @app.put("/api/v1/strength/maxes/{lift}")
    def put_max(lift: str, entered: LiftMax, user: User):
        if lift not in strength.LIFTS:
            raise HTTPException(404, "Exercise not found")
        if not strength.LIFTS[lift].body and entered.weight is None:
            raise HTTPException(422, "Enter a weight")
        store.save_max(lift, entered.weight, entered.reps, entered.unit, user)
        return get_strength(user)

    @app.delete("/api/v1/strength/maxes/{lift}")
    def delete_max(lift: str, user: User):
        """Go back to the best logged lift."""
        store.delete_max(lift, user)
        return get_strength(user)

    @app.get("/api/v1/finance")
    def get_finance(first_day: date, last_day: date, user: User):
        """Balances and holdings are current; transactions are limited to the requested days."""
        return {"portfolio": store.portfolio(user),
                "accounts": store.list_imports("0001-01-01", "9999-12-31", ("account",), user),
                "holdings": store.list_imports("0001-01-01", "9999-12-31", ("holding",), user),
                "transactions": store.list_imports(first_day.isoformat(), last_day.isoformat(), ("transaction",), user)[::-1]}

    @app.get("/api/v1/connections")
    def get_connections(user: User):
        return connections.status(user)

    @app.post("/api/v1/connections/{provider}/start")
    def start_connection(provider: Provider, user: User):
        try:
            return {"url": connections.start(provider, user)}
        except ConnectorError as problem:
            raise HTTPException(409, str(problem)) from None

    @app.post("/api/v1/connections/{provider}/sync", status_code=204)
    def sync_connection(provider: Provider, user: User):
        error = connections.sync(provider, user)
        if error:
            raise HTTPException(409, error)

    @app.delete("/api/v1/connections/{provider}", status_code=204)
    def delete_connection(provider: Provider, user: User):
        connections.disconnect(provider, user)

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
    def put_imports(source: DeviceSource, snapshot: ImportSnapshot, user: User):
        body = snapshot.model_dump(mode="json")
        store.replace_imports(source, body["first_day"], body["last_day"], body["items"], user)

    @app.delete("/api/v1/imports/{source}", status_code=204)
    def delete_imports(source: DeviceSource, user: User):
        store.delete_imports(source, user)

    @app.get("/api/v1/today")
    def get_today(user: User):
        today = datetime.now(timezone.utc).date().isoformat()
        entries = [e for e in store.list(limit=200, user_id=user) if e["kind"] in ("event", "workout") and e["starts_at"] and e["starts_at"][:10] == today]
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

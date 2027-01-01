"""Server-side connections to Oura, SnapTrade (brokerages) and Plaid (banks).

Developer keys come from the environment. Per-user credentials are encrypted in SQLite.
Results land in the shared imports table, which the MCP tools never read.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import logging
import os
import secrets
import threading
import time
from collections.abc import Mapping
from datetime import date, datetime, timedelta, timezone
from urllib.parse import urlencode

import httpx
from cryptography.fernet import Fernet, InvalidToken

from .store import OWNER, Store, utc_now

logger = logging.getLogger("myday.connectors")
STATE_TTL = 600
# It logs full request addresses, and some providers take tokens there.
logging.getLogger("httpx").setLevel(logging.WARNING)


class ConnectorError(Exception):
    """A message that is safe to show: never contains credentials or provider URLs."""


def item(external_id, kind, title, day, *, detail="", starts_at=None, ends_at=None, **data):
    return {"external_id": external_id, "kind": kind, "title": title[:500], "detail": detail[:1000], "day": day,
            "starts_at": starts_at, "ends_at": ends_at, "all_day": False,
            "data": {k: float(v) for k, v in data.items() if v is not None}}


def as_utc(value: str) -> str:
    return datetime.fromisoformat(value).astimezone(timezone.utc).isoformat().replace("+00:00", "Z")


class Connector:
    title = ""
    required: tuple[str, ...] = ()
    hints = {401: "reconnect it", 403: "access refused; check your membership or plan", 429: "rate limited; try later"}

    def __init__(self, env: Mapping[str, str], http: httpx.Client, public_host: str):
        self.env, self.http, self.public_host = env, http, public_host

    def call(self, method: str, url: str, **kwargs):
        try:
            response = self.http.request(method, url, **kwargs)
        except httpx.HTTPError:
            raise ConnectorError(f"Could not reach {self.title}") from None
        if response.status_code >= 400:
            raise ConnectorError(f"{self.title} returned HTTP {response.status_code}: {self.hints.get(response.status_code, 'request failed')}")
        return response.json() if response.content else {}

    def start(self, secret: dict, state: str) -> tuple[str, dict]:
        """Return the page to open and the credentials to keep while waiting."""
        raise NotImplementedError

    def sync(self, secret: dict, save, store: Store, user_id: str) -> None:
        raise NotImplementedError

    def revoke(self, secret: dict) -> None:
        pass


class Oura(Connector):
    title = "Oura"
    required = ("OURA_CLIENT_ID", "OURA_CLIENT_SECRET")
    api = "https://api.ouraring.com"

    @property
    def redirect_uri(self):
        return f"https://{self.public_host}/connect/oura/callback"

    def start(self, secret, state):
        verifier = secrets.token_urlsafe(64)
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
        query = {"response_type": "code", "client_id": self.env["OURA_CLIENT_ID"], "redirect_uri": self.redirect_uri,
                 "scope": "daily workout", "state": state, "code_challenge": challenge, "code_challenge_method": "S256"}
        return "https://cloud.ouraring.com/oauth/authorize?" + urlencode(query), {**secret, "verifier": verifier}

    def token(self, **form):
        reply = self.call("POST", f"{self.api}/oauth/token", data={
            **form, "client_id": self.env["OURA_CLIENT_ID"], "client_secret": self.env["OURA_CLIENT_SECRET"]})
        return {"access_token": reply["access_token"], "refresh_token": reply["refresh_token"],
                "expires_at": time.time() + reply.get("expires_in", 3600)}

    def finish(self, secret, code):
        return self.token(grant_type="authorization_code", code=code, redirect_uri=self.redirect_uri,
                          code_verifier=secret["verifier"])

    def collect(self, token, name, first, last):
        params, rows = {"start_date": first.isoformat(), "end_date": last.isoformat()}, []
        while True:
            page = self.call("GET", f"{self.api}/v2/usercollection/{name}", params=params,
                             headers={"Authorization": f"Bearer {token}"})
            rows += page["data"]
            if not page.get("next_token"):
                return rows
            params = {**params, "next_token": page["next_token"]}

    def sync(self, secret, save, store, user_id):
        if "access_token" not in secret:
            raise ConnectorError("Finish signing in to Oura")
        if secret["expires_at"] < time.time() + 300:
            secret = self.token(grant_type="refresh_token", refresh_token=secret["refresh_token"])
            save(secret)  # Refresh tokens are single use, so keep the new one before anything can fail.
        # One extra day covers time zones ahead of UTC and end dates treated as exclusive.
        first, last = date.today() - timedelta(days=30), date.today() + timedelta(days=1)
        rows = {name: self.collect(secret["access_token"], name, first, last)
                for name in ("daily_sleep", "daily_readiness", "daily_activity", "sleep", "workout")}
        days: dict[str, dict] = {}
        for row in rows["daily_sleep"]:
            days.setdefault(row["day"], {})["sleep_score"] = row.get("score")
        for row in rows["daily_readiness"]:
            days.setdefault(row["day"], {})["readiness"] = row.get("score")
        for row in rows["daily_activity"]:
            days.setdefault(row["day"], {}).update(activity_score=row.get("score"), steps=row["steps"], kcal=row["active_calories"])
        for row in rows["sleep"]:
            if row.get("type") == "long_sleep":
                day = days.setdefault(row["day"], {})
                if row.get("total_sleep_duration") is not None:
                    day["sleep"] = day.get("sleep", 0) + row["total_sleep_duration"] / 60
                day.update(hrv=row.get("average_hrv"), rhr=row.get("lowest_heart_rate"))
        items = [item(f"day-{day}", "health", "Daily health", day, **data) for day, data in days.items()]
        for row in rows["workout"]:
            start, end = datetime.fromisoformat(row["start_datetime"]), datetime.fromisoformat(row["end_datetime"])
            items.append(item(row["id"], "workout", row.get("label") or row["activity"].replace("_", " ").capitalize(), row["day"],
                              detail="Oura", starts_at=as_utc(row["start_datetime"]), ends_at=as_utc(row["end_datetime"]),
                              minutes=(end - start).total_seconds() / 60, kcal=row.get("calories")))
        bounds = first.isoformat(), last.isoformat()
        store.replace_imports("oura", *bounds, [i for i in items if bounds[0] <= i["day"] <= bounds[1]], user_id)

    def revoke(self, secret):
        if "access_token" in secret:
            self.call("POST", f"{self.api}/oauth/revoke", params={"access_token": secret["access_token"]})


class SnapTrade(Connector):
    """Uses a Personal key, which may only ever reach its owner's brokerages. Connections are read-only."""
    title = "Brokerage (SnapTrade)"
    required = ("SNAPTRADE_CLIENT_ID", "SNAPTRADE_CONSUMER_KEY")
    hints = {**Connector.hints, 401: "check SNAPTRADE_CLIENT_ID and SNAPTRADE_CONSUMER_KEY on the server, and that it is a Personal key",
             503: "it is still loading your accounts; sync again in a few minutes"}
    api = "https://api.snaptrade.com"

    def signed(self, method, path, body=None):
        query = urlencode({"clientId": self.env["SNAPTRADE_CLIENT_ID"], "timestamp": int(time.time())})
        payload = json.dumps({"content": body, "path": path, "query": query}, separators=(",", ":"), sort_keys=True)
        digest = hmac.new(self.env["SNAPTRADE_CONSUMER_KEY"].encode(), payload.encode(), hashlib.sha256).digest()
        return self.call(method, f"{self.api}{path}?{query}", json=body, headers={"Signature": base64.b64encode(digest).decode()})

    def start(self, secret, state):
        return self.signed("POST", "/snapTrade/login", {"connectionType": "read"})["redirectURI"], secret

    def sync(self, secret, save, store, user_id):
        today, items, present, values, history = date.today().isoformat(), [], set(), {}, {}
        for account in self.signed("GET", "/accounts/all")["results"]:
            # SnapTrade leaves the status out when the brokerage does not report one.
            if account.get("status") in ("closed", "archived") or account.get("is_paper"):
                continue
            name, worth = account.get("display_name") or "Account", account.get("net_value") or {}
            items.append(item(account["id"], "account", name, today, detail=worth.get("currency") or "", value=worth.get("amount")))
            if account["kind"] != "investment":
                continue
            present.add(account["id"])
            if worth.get("amount") is not None:
                values[account["id"]] = (float(worth["amount"]), worth.get("currency") or "USD")
            history[account["id"]] = self.history(account["id"])
            for n, position in enumerate(self.signed("GET", f"/accounts/{account['id']}/positions/all")["results"]):
                instrument = position["instrument"]
                symbol = instrument.get("symbol") or instrument.get("code") or "Unknown"
                items.append(item(f"{account['id']}|{n}", "holding", symbol, today, units=position.get("units"), price=position.get("price"),
                                  detail=" · ".join(filter(None, [instrument.get("description"), name, position.get("currency")]))))
        store.replace_imports("snaptrade", "0001-01-01", "9999-12-31", items, user_id)
        store.record_balances("snaptrade", present, values, history, user_id)

    def history(self, account_id):
        """Up to a year of estimates. An optional, experimental add-on, so balances must sync without it."""
        try:
            reply = self.signed("GET", f"/accounts/{account_id}/balanceHistory")
            return [(date.fromisoformat(p["date"]).isoformat(), float(p["total_value"]), reply.get("currency") or "USD") for p in reply["history"]]
        except (ConnectorError, KeyError, TypeError, ValueError) as problem:
            logger.info("No balance history: %s", type(problem).__name__)
            return []


class Plaid(Connector):
    title = "Bank (Plaid)"
    required = ("PLAID_CLIENT_ID", "PLAID_SECRET")

    def post(self, path, **body):
        host = "sandbox" if self.env.get("PLAID_ENV") == "sandbox" else "production"
        return self.call("POST", f"https://{host}.plaid.com{path}", json={
            "client_id": self.env["PLAID_CLIENT_ID"], "secret": self.env["PLAID_SECRET"], **body})

    def start(self, secret, state):
        reply = self.post("/link/token/create", client_name="MyDay", language="en", country_codes=["US"],
                          user={"client_user_id": secret.get("user", OWNER)}, products=["transactions"], hosted_link={})
        return reply["hosted_link_url"], {**secret, "pending": [*secret.get("pending", []), reply["link_token"]][-5:]}

    def sync(self, secret, save, store, user_id):
        secret = {**secret, "items": list(secret.get("items", [])), "pending": list(secret.get("pending", []))}
        for link_token in list(secret["pending"]):
            link = self.post("/link/token/get", link_token=link_token)
            added = [r for s in link.get("link_sessions") or [] for r in (s.get("results") or {}).get("item_add_results", [])]
            for result in added:
                bank = self.post("/item/public_token/exchange", public_token=result["public_token"])
                secret["items"].append({"access_token": bank["access_token"], "cursor": "",
                                        "name": (result.get("institution") or {}).get("name") or "Bank"})
            if added or datetime.fromisoformat(link["expiration"]) < datetime.now(timezone.utc):
                secret["pending"].remove(link_token)
                save(secret)
        if not secret["items"]:
            raise ConnectorError("Finish signing in to your bank, then sync")
        for bank in secret["items"]:
            cursor, upserts, removed = bank["cursor"], [], []
            while True:
                page = self.post("/transactions/sync", access_token=bank["access_token"], cursor=cursor, count=500)
                for t in page["added"] + page["modified"]:
                    category = ((t.get("personal_finance_category") or {}).get("primary") or "").replace("_", " ").capitalize()
                    upserts.append(item(t["transaction_id"], "transaction", t.get("merchant_name") or t.get("name") or "Transaction", t["date"],
                                        detail=" · ".join(filter(None, [category, bank["name"], t.get("iso_currency_code"), "Pending" if t["pending"] else ""])),
                                        amount=t["amount"]))
                removed += [t["transaction_id"] for t in page["removed"]]
                cursor = page["next_cursor"]
                if not page["has_more"]:
                    break
            # Rows first: if saving the cursor fails, the next sync safely repeats the same changes.
            store.merge_imports("plaid", upserts, removed, user_id)
            bank["cursor"] = cursor
            save(secret)

    def revoke(self, secret):
        for bank in secret.get("items", []):
            self.post("/item/remove", access_token=bank["access_token"])


PROVIDERS: dict[str, type[Connector]] = {"oura": Oura, "snaptrade": SnapTrade, "plaid": Plaid}


class Connections:
    def __init__(self, store: Store, env: Mapping[str, str] | None = None, http: httpx.Client | None = None, public_host: str = ""):
        env = os.environ if env is None else env
        http = http or httpx.Client(timeout=30, headers={"User-Agent": "MyDay/1.0"})
        self.store = store
        self.providers = {name: cls(env, http, public_host) for name, cls in PROVIDERS.items()}
        key = env.get("MYDAY_ENCRYPTION_KEY", "")
        self.cipher = Fernet(base64.urlsafe_b64encode(hashlib.sha256(key.encode()).digest())) if len(key) >= 32 else None
        self.configured = {name: bool(self.cipher and public_host and all(env.get(k) for k in p.required)) for name, p in self.providers.items()}
        self.states: dict[str, tuple[str, str, float]] = {}
        self.locks = {name: threading.Lock() for name in PROVIDERS}

    def _provider(self, name, user_id):
        if name == "snaptrade" and user_id != OWNER:
            raise ConnectorError("This server's SnapTrade key only covers its owner's accounts")
        if not self.configured[name]:
            raise ConnectorError(f"{self.providers[name].title} is not set up on the server yet")
        return self.providers[name]

    def _load(self, name, user_id):
        row = self.store.get_connection(name, user_id)
        if not row:
            return None
        try:
            return json.loads(self.cipher.decrypt(row["secret"].encode()))
        except InvalidToken:
            raise ConnectorError("Saved sign-in cannot be read; the encryption key changed. Disconnect and reconnect.") from None

    def _save(self, name, secret, user_id):
        self.store.save_connection(name, self.cipher.encrypt(json.dumps(secret).encode()).decode(), user_id)

    def status(self, user_id=OWNER):
        rows = {row["provider"]: row for row in self.store.list_connections(user_id)}
        return [{"provider": name, "title": p.title, "configured": self.configured[name], "connected": name in rows,
                 "last_sync": rows.get(name, {}).get("last_sync"), "error": rows.get(name, {}).get("error")}
                for name, p in self.providers.items()]

    def start(self, name, user_id=OWNER):
        provider = self._provider(name, user_id)
        with self.locks[name]:
            now = time.time()
            self.states = {s: v for s, v in self.states.items() if v[2] > now}
            state = secrets.token_urlsafe(32)
            url, secret = provider.start({**(self._load(name, user_id) or {}), "user": user_id}, state)
            self.states[state] = (name, user_id, now + STATE_TTL)
            self._save(name, secret, user_id)
            return url

    def finish_oura(self, state, code):
        name, user_id, expires = self.states.pop(state, ("", "", 0))
        if name != "oura" or expires < time.time():
            raise ConnectorError("This sign-in link expired. Start again from MyDay.")
        with self.locks["oura"]:
            self._save("oura", self._provider("oura", user_id).finish(self._load("oura", user_id) or {}, code), user_id)
        self.sync("oura", user_id)

    def sync(self, name, user_id=OWNER):
        """Returns an error message, or None when the sync worked."""
        with self.locks[name]:
            try:
                provider, secret = self._provider(name, user_id), self._load(name, user_id)
                if secret is None and name == "snaptrade":
                    # Its key already reaches accounts that were linked on SnapTrade's own site.
                    secret = {"user": user_id}
                    self._save(name, secret, user_id)
                if secret is None:
                    raise ConnectorError("Not connected")
                provider.sync(secret, lambda s: self._save(name, s, user_id), self.store, user_id)
                error = None
            except ConnectorError as problem:
                error = str(problem)
            except Exception as problem:  # Provider changed shape: report it without leaking the payload.
                logger.error("%s sync failed: %s", name, type(problem).__name__)
                error = "Unexpected response; nothing was changed"
            self.store.mark_connection(name, utc_now() if error is None else None, error, user_id)
            return error

    def sync_all(self):
        for user_id, provider in self.store.all_connections():
            if self.configured.get(provider):
                self.sync(provider, user_id)

    def disconnect(self, name, user_id=OWNER):
        with self.locks[name]:
            try:
                secret = self._load(name, user_id) if self.configured[name] else None
                if secret:
                    self.providers[name].revoke(secret)
            except Exception as problem:
                logger.warning("%s revoke failed: %s", name, type(problem).__name__)
            self.store.delete_connection(name, user_id)
            self.store.delete_imports(name, user_id)

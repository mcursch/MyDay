"""Passwords, sessions and guess limiting. Only hashes are stored."""
from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import threading
import time
from datetime import datetime, timedelta, timezone

from .store import Store

IDLE_DAYS = 60
MAX_FAILURES, FAILURE_WINDOW = 10, 900
# Each hash needs 64 MB, so cap how many a flood of sign-ins can run at once.
_hashing = threading.BoundedSemaphore(2)


def _scrypt(password: str, salt: bytes) -> bytes:
    with _hashing:
        return hashlib.scrypt(password.encode(), salt=salt, n=2**16, r=8, p=1, maxmem=2**27)


def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    return base64.b64encode(salt + _scrypt(password, salt)).decode()


def check_password(password: str, stored: str) -> bool:
    raw = base64.b64decode(stored)
    return hmac.compare_digest(_scrypt(password, raw[:16]), raw[16:])


def token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


class TooManyAttempts(Exception):
    pass


class Auth:
    def __init__(self, store: Store):
        self.store = store
        self.failures: dict[str, list[float]] = {}
        self.lock = threading.Lock()
        # Checked for unknown usernames so response time does not reveal which exist.
        self.decoy = hash_password(secrets.token_urlsafe(16))

    def attempt(self, key: str, check):
        """Run check(), counting failures per key. Counted up front so parallel guesses cannot slip past."""
        now = time.monotonic()
        with self.lock:
            self.failures = {k: recent for k, times in self.failures.items() if (recent := [t for t in times if now - t < FAILURE_WINDOW])}
            if len(self.failures.get(key, [])) >= MAX_FAILURES:
                raise TooManyAttempts
            self.failures.setdefault(key, []).append(now)
        result = check()
        if result:
            with self.lock:
                self.failures.pop(key, None)
        return result

    def login(self, username: str, password: str):
        name = username.strip().casefold()

        def check():
            user = self.store.find_user(name)
            matches = check_password(password, user["password"] if user else self.decoy)
            return user if user and matches else None
        return self.attempt("login:" + name, check)

    def open_session(self, user_id: str, label: str) -> str:
        token = secrets.token_urlsafe(32)
        self.store.add_session(token_hash(token), user_id, label, self._expiry())
        return token

    def session_user(self, token: str):
        return self.store.use_session(token_hash(token), self._expiry()) if token else None

    @staticmethod
    def _expiry():
        return (datetime.now(timezone.utc) + timedelta(days=IDLE_DAYS)).isoformat()

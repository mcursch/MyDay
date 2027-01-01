"""Forgotten password: docker compose exec myday python -m myday.reset_password"""
import getpass
import os

from .auth import hash_password
from .store import OWNER, Store


def main():
    store = Store(os.environ["MYDAY_DB"])
    user = store.get_user(OWNER)
    if not user:
        raise SystemExit("No account yet. Create it on the MyDay website.")
    password = getpass.getpass(f"New password for {user['username']} (12+ characters): ")
    if len(password) < 12 or password != getpass.getpass("Repeat: "):
        raise SystemExit("Passwords must match and have at least 12 characters. Nothing changed.")
    store.set_password(OWNER, hash_password(password))
    print("Password changed. Every device has been signed out.")


if __name__ == "__main__":
    main()

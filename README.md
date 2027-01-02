# MyDay

A private daily dashboard with a same-origin REST API and a read-only interactive Claude MCP App.

- Frontend: React + Vite at `/`
- Health: `GET /health` (public)
- OpenAPI: `/docs` (schema only; no private data)
- REST: `/api/v1/entries`, `/api/v1/expenses`, `/api/v1/today`, and `/api/v1/access` (Bearer token)
- Claude custom connector: `https://<host>/mcp/` (Bearer read token); `show_myday` opens the in-chat dashboard
- iPhone prototype: [`iOS/`](iOS/README.md) (native SwiftUI, VPS-backed entries with on-device read cache, Xcode build required)

## Run locally

Requires Python 3.11+ and Node.js. The old repository committed `node_modules`, but those copies are incomplete; **use a clean install**.

```bash
cd MyDay && npm ci && npm run build && cd ..
python3 -m venv .venv && .venv/bin/pip install -e './api[test]'
export MYDAY_DB="$PWD/api/myday-dev.db"
export MYDAY_STATIC_DIR="$PWD/MyDay/dist"
export MYDAY_READ_TOKEN="$(python3 -c 'import secrets;print(secrets.token_urlsafe(48))')"
export MYDAY_WRITE_TOKEN="$(python3 -c 'import secrets;print(secrets.token_urlsafe(48))')"
.venv/bin/uvicorn myday.main:app --host 127.0.0.1 --port 8000
```

Open `http://localhost:8000` and create your account, using the write token as the setup code. HTTPS is required for remote use.

## Muscle ranks

`GET /api/v1/strength` ranks 13 muscle groups from Newbie to World class using a current max per exercise, adjusted for bodyweight. `PUT /api/v1/strength/maxes/{exercise}` sets a max; it stands until a workout logged later beats it, and `DELETE` returns to the best logged lift. `PUT /api/v1/strength/profile` sets `bodyweight`, `unit` and `standard` (`men` or `women`). The standards and the exercise-to-muscle table are approximations kept in `api/myday/strength.py`; custom exercises are not counted. Ranks and bodyweight are not available to Claude's connector.

## Accounts

- The first visit, on the website or iPhone, creates the single account; the setup code is `MYDAY_WRITE_TOKEN`. It takes ownership of all existing data. Public sign-up does not exist.
- Until that account exists, both shared tokens keep working as before. Afterwards the write token is retired, and the read token works only for Claude's MCP endpoint.
- The website uses an HttpOnly cookie; its changes must send `X-MyDay: 1`. The iPhone uses a bearer session token from `POST /api/v1/auth/login` with `"client":"ios"`. Sessions end after 60 idle days, on sign-out, or when the password changes.
- After 10 failed sign-ins for a username, that username is paused for 15 minutes. Signed-in devices keep working.
- Forgotten password, on the VPS: `docker compose -f compose.yaml -f compose.traefik.yaml exec myday python -m myday.reset_password`
- Every row carries a `user_id`. MCP and the SnapTrade Personal key always act for the first account.

## API example

These use the shared tokens, which work only before the account exists. Afterwards send a session token instead.


```bash
curl -X POST http://127.0.0.1:8000/api/v1/entries   -H "Authorization: Bearer $MYDAY_WRITE_TOKEN"   -H 'Content-Type: application/json'   -d '{"kind":"event","title":"Team meeting","details":"Discuss roadmap","starts_at":"2027-01-01T14:00:00Z"}'
curl -H "Authorization: Bearer $MYDAY_READ_TOKEN" http://127.0.0.1:8000/api/v1/today
```

Types: `event`, `workout`, `journal`. `GET /api/v1/entries?kind=journal&limit=50&offset=0` lists a page of entries (max 200 per page). `PATCH /api/v1/entries/{id}` updates `title`, `details`, `starts_at`, or `completed`; `DELETE` removes it. Dates must carry a timezone and are stored in UTC. Workouts also accept `exercises`: each has `name`, `type` (`strength`, `timed`, `cardio`), `unit` (`lb`/`kg`, or `mi`/`km` for cardio) and `sets` of `reps`, `weight`, `seconds` and `distance`. SQLite persists on the Docker volume.

Expenses live at `/api/v1/expenses` with the same list, get, create, `PATCH`, and `DELETE` pattern: `title`, `amount_cents` (whole US cents), `category`, `spent_on` (`YYYY-MM-DD`), and `notes`. They are deliberately not an entry `kind`, because iPhone builds up to 12.1 cannot decode unknown kinds. Claude's MCP tools do not return expenses.

Habits live at `/api/v1/habits`. `GET` needs `?today=YYYY-MM-DD` (the client's own date) and returns each habit with its streak and last seven days, plus `progress`: how many habits were done out of how many, for each day of the last year with any done; `POST` creates, `PUT /{id}` replaces, `DELETE /{id}` removes it with its history. `PUT /{id}/days/{day}` with `{"amount": 3}` sets that day's total. Claude's MCP tools do not return habits.

## Connected apps

The iPhone uploads Apple Health and Apple Calendar when enabled in Settings. Dated MyDay events also sync both ways with a "MyDay" calendar on the iPhone; this happens while the app is open, and `CalendarPlan.swift` holds the rules. The server syncs Oura, SnapTrade (read-only brokerages) and Plaid (bank transactions) hourly; each stays off until its keys and `MYDAY_ENCRYPTION_KEY` are in `.env` (see `.env.example`). User credentials are encrypted in SQLite, so back up the key separately from the database.

- Register `https://<host>/connect/oura/callback` as the Oura redirect URI.
- Each brokerage sync records account values in `balances` for the Finance graph: hourly for a week, then one a day. SnapTrade's optional balance history add-on fills in up to a year of estimates from before that. `/accounts/all` itself refreshes about daily.
- The SnapTrade Personal key may only access its owner's accounts. Serving anyone else needs a commercial key and per-user credentials.
- Imported data is never returned by the MCP tools. Oura's agreement forbids giving its API data to AI models; keep it that way when adding tools.

## Deploy on the VPS

1. Clone this repo on the host, copy `.env.example` to `.env`, and generate **two distinct** random tokens. Keep `.env` mode `600`.
2. Build and launch: `docker compose -f compose.yaml -f compose.traefik.yaml up -d --build`.
3. Check `docker compose ps`, `curl http://127.0.0.1:18080/health`, then external HTTPS certificate and `https://myday.srv1891388.hstgr.cloud/health`.
4. Back up the named `myday_data` volume before upgrades; do not commit database contents or tokens.

The base `compose.yaml` binds a local-only port; **without the Traefik override the site is NOT publicly reachable**. The override matches this VPS's existing host-network Traefik Docker provider, `websecure` entrypoint, and `letsencrypt` resolver; it adds a separate MyDay hostname without changing Hermes routes. Never expose port 8000 directly or use HTTP for tokens.

### Automatic deployment (VPS)

The VPS can check GitHub `main` about every five minutes without an inbound webhook or GitHub deploy secret. Install the versioned poller and systemd units once on the VPS:

```bash
cd /docker/myday
sudo install -m 755 deploy/auto-deploy.sh /usr/local/sbin/myday-autodeploy
sudo install -m 644 deploy/myday-autodeploy.service deploy/myday-autodeploy.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now myday-autodeploy.timer
sudo systemctl start myday-autodeploy.service
systemctl status myday-autodeploy.timer
```

After a laptop change is pushed to `main`, the timer fetches it, fast-forwards the clean VPS checkout, builds the Docker image, waits for the container health check, then records the deployed SHA. Failed builds are retried on the next tick; a dirty checkout or force-push is refused. Check `journalctl -u myday-autodeploy.service -n 100 --no-pager` and `cat /var/lib/myday-autodeploy/last-success` for status. The ignored `.env` and Docker data volume are not touched. If you edit the poller or systemd unit files themselves, re-run the install commands above; the installed service files do not self-update. **Anyone with push access to `main` can thereby deploy code on the VPS**; use branch protection/reviews if that trust is too broad.

## Connect Claude

In Claude's connectors page choose **+ Add → Add custom connector**, enter the remote MCP URL `https://myday.srv1891388.hstgr.cloud/mcp/` (the server also accepts `/mcp` without a trailing slash), sign-in method **API key**, send as **Authorization: Bearer** and enter only the raw `MYDAY_READ_TOKEN` value. Claude adds the `Bearer` prefix automatically. This exposes `list_entries`, `today_summary`, and `show_myday` read-only tools to Claude. Ask Claude **“Show my MyDay dashboard”** to call `show_myday` and render the interactive in-chat card. Its Refresh button fetches current entries through MCP; no API token is embedded in the UI. The REST write token is for adding entries and must not be entered as the Claude key. Claude's pin/side-panel interface may depend on the account and client; an inline card does not guarantee a persistent pinned widget.

## Tests

```bash
.venv/bin/pytest -q api/tests
cd MyDay && npm run build
```

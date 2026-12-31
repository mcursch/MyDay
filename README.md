# MyDay

A private daily dashboard with a same-origin REST API and a read-only Claude remote MCP connector.

- Frontend: React + Vite at `/`
- Health: `GET /health` (public)
- OpenAPI: `/docs` (schema only; no private data)
- REST: `/api/v1/entries` and `/api/v1/today` (Bearer token)
- Claude custom connector: `https://<host>/mcp/` (Bearer read token)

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

Open `http://127.0.0.1:8000` and enter the write token to view/add entries. Read token allows viewing only. Tokens remain in browser session storage, never in a URL or repository. HTTPS is required for remote use.

## API example

```bash
curl -X POST http://127.0.0.1:8000/api/v1/entries   -H "Authorization: Bearer $MYDAY_WRITE_TOKEN"   -H 'Content-Type: application/json'   -d '{"kind":"event","title":"Team meeting","details":"Discuss roadmap","starts_at":"2027-01-01T14:00:00Z"}'
curl -H "Authorization: Bearer $MYDAY_READ_TOKEN" http://127.0.0.1:8000/api/v1/today
```

Types: `event`, `workout`, `journal`. `GET /api/v1/entries?kind=journal&limit=50` lists entries. `PATCH /api/v1/entries/{id}` updates `title`, `details`, `starts_at`, or `completed`; `DELETE` removes it. Dates must carry a timezone and are stored in UTC. SQLite persists on the Docker volume.

## Deploy on the VPS

1. Get host SSH access and inspect the **existing Traefik Docker network, entrypoint, TLS resolver** (don't replace Hermes routes).
2. Clone this repo on the host, copy `.env.example` to `.env`, generate **two distinct** random tokens and fill in `TRAEFIK_NETWORK`/`TRAEFIK_CERTRESOLVER`. Keep `.env` mode `600`.
3. Build and launch: `docker compose -f compose.yaml -f compose.traefik.yaml up -d --build`.
4. Check `docker compose ps`, `curl http://127.0.0.1:18080/health`, then external HTTPS certificate and `https://myday.srv1891388.hstgr.cloud/health`.
5. Back up the named `myday_data` volume before upgrades; do not commit database contents or tokens.

The base `compose.yaml` binds a local-only port; **without the Traefik override the site is NOT publicly reachable**. `compose.traefik.yaml` assumes Traefik has a Docker provider and an existing certificate resolver; inspect host settings first. Never expose port 8000 directly or use HTTP for tokens.

## Connect Claude

In Claude's custom connector settings choose a remote MCP server URL `https://myday.srv1891388.hstgr.cloud/mcp/`, sign-in method **API key**, send as **Authorization: Bearer** and enter `MYDAY_READ_TOKEN`. This exposes `list_entries` and `today_summary` read-only tools to Claude. The REST write token is for adding entries and must not be entered as the Claude key. This is a text/tool connector, **not yet an interactive MCP App UI**; a visual inline Claude widget is a separate next step.

## Tests

```bash
.venv/bin/pytest -q api/tests
cd MyDay && npm run build
```

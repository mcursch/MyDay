#!/usr/bin/env bash
# Poll origin/main and deploy only new, successfully built MyDay revisions.
set -euo pipefail
export GIT_TERMINAL_PROMPT=0

repo=/docker/myday
state_dir=/var/lib/myday-autodeploy
state_file="$state_dir/last-success"
compose=(docker compose -f compose.yaml -f compose.traefik.yaml)

healthy() {
  local address
  address=$("${compose[@]}" port myday 8000) || return 1
  curl --fail --silent --show-error --max-time 10 "http://$address/health" >/dev/null
}

# Prevent manual runs overlapping the timer. A skipped lock is not a failure.
exec 9>/run/lock/myday-autodeploy.lock
flock -n 9 || exit 0
cd "$repo"

# Never discard local edits (including a maintainer's work in progress).
if [[ -n "$(git status --porcelain)" ]]; then
  echo 'MyDay checkout has local changes; refusing to auto-deploy' >&2
  exit 1
fi

git fetch --quiet origin refs/heads/main:refs/remotes/origin/main
target=$(git rev-parse refs/remotes/origin/main)
current=$(git rev-parse HEAD)
last_success=$(cat "$state_file" 2>/dev/null || true)

# Retry a failed build on the next tick, and repair an unhealthy container.
if [[ "$target" == "$current" && "$target" == "$last_success" ]] && healthy >/dev/null 2>&1; then
  exit 0
fi

if ! git merge-base --is-ancestor "$current" "$target"; then
  echo "Refusing non-fast-forward change: local=$current remote=$target" >&2
  exit 1
fi

if [[ "$current" != "$target" ]]; then
  git merge --ff-only "$target"
fi

"${compose[@]}" config --quiet
"${compose[@]}" up -d --build --wait
healthy

install -d -m 700 "$state_dir"
tmp=$(mktemp "$state_dir/.last-success.XXXXXX")
trap 'rm -f "$tmp"' EXIT
printf '%s\n' "$target" > "$tmp"
chmod 600 "$tmp"
mv -f "$tmp" "$state_file"
echo "MyDay deployed and healthy: $target"

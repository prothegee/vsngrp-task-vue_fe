#!/usr/bin/env bash
# debug-fe.sh: install deps and run the web-sample frontend.
set -euo pipefail

# always run relative to this script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# guard: fail clearly if 8080 is taken, otherwise vite silently drifts to 8081 and login breaks on CORS
if ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE '[:.]8080$'; then
  echo "port 8080 is already in use. free it (e.g. 'fuser -k 8080/tcp') then re-run this script." >&2
  exit 1
fi

npm install

# vite dev run, open http://127.0.0.1:8080
cd apps
npm install
npm run sample

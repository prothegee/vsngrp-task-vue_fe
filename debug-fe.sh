#!/usr/bin/env bash
# debug-fe.sh: install deps and run the web-sample frontend.
set -euo pipefail

# always run relative to this script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

npm install

# vite dev run, open http://127.0.0.1:8080
cd apps
npm install
npm run sample

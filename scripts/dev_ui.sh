#!/bin/sh
# Start the UI development loop: generate the client once so Vite can start
# against a fresh contract even before the API is up, keep regenerating it while
# the API's contract changes, and run Vite against it.
#
# Pair with `make dev` in another shell. The standalone counterpart is
# `make client-watch`.
set -eu
cd "$(dirname "$0")/.."

CLIENT_BUILD_DIR="${CLIENT_BUILD_DIR:-_build_client}" sh scripts/generate_client.sh

node scripts/watch_client.mjs &
watcher=$!
trap 'kill "$watcher" 2>/dev/null || true' EXIT INT TERM

cd ui
npm install --no-audit --no-fund
npm run dev

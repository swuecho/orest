#!/bin/sh
# Regenerate the OpenAPI document and the TypeScript API client from the current
# backend contract.
#
# The generated client and openapi.json are not committed (see .gitignore), so
# every UI build needs a fresh copy. Running this from `make doctor` / `make dev`
# keeps local development from compiling against a stale contract; `make client`
# refreshes it on demand.
#
# Honors CLIENT_BUILD_DIR so callers can reuse their own dune build directory and
# avoid clashing with a running watcher. Makefile targets default it to
# _build_client, because a build that targets a watcher's directory attaches to
# that watcher's RPC and can hang indefinitely.
set -eu
cd "$(dirname "$0")/.."

if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
  echo 'generate_client: node and npm are required' >&2
  exit 1
fi

if [ ! -d client/node_modules ]; then
  echo 'Installing client dependencies...' >&2
  (cd client && npm ci --no-audit --no-fund) >&2
fi

generate_spec() {
  build_dir="${CLIENT_BUILD_DIR:-_build}"
  exe="$build_dir/default/scripts/export_openapi.exe"

  # Build the exporter with `dune build` and run the produced binary directly.
  # `dune exec` attaches to a running `dune --watch` RPC and hangs when the same
  # build directory has a watcher (the common `make dev` + `make dev-ui` pairing),
  # whereas a build request is forwarded and returns.
  if command -v opam >/dev/null 2>&1; then
    opam exec -- dune build --build-dir "$build_dir" ./scripts/export_openapi.exe
    opam exec -- "$exe" --output openapi.json
  else
    dune build --build-dir "$build_dir" ./scripts/export_openapi.exe
    "$exe" --output openapi.json
  fi
}

echo 'Exporting openapi.json and regenerating the TypeScript client...' >&2
generate_spec >&2
(cd client && npm run generate:client) >&2

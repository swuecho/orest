#!/bin/sh
set -eu

: "${DATABASE_URL:=postgresql://todo:todo@localhost:5439/todobackend_test}"
: "${PORT:=18081}"
: "${JWT_SECRET:=integration-test-secret-not-for-production}"
: "${REALWORLD_SPEC_REV:=5d510ce6ec41bb97723e92fbd8d3e3458a381c09}"
export DATABASE_URL

database_name=${DATABASE_URL##*/}
database_name=${database_name%%\?*}
case "$database_name" in
  *test* | *integration*) ;;
  *)
    echo "Refusing to run against a database not named for testing: $DATABASE_URL" >&2
    exit 2
    ;;
esac

for command in migra dune hurl git curl; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "Required command is missing: $command" >&2
    exit 127
  fi
done

temporary_directory=""
server_pid=""
cleanup() {
  if [ -n "$server_pid" ]; then
    kill "$server_pid" >/dev/null 2>&1 || true
    wait "$server_pid" >/dev/null 2>&1 || true
  fi
  if [ -n "$temporary_directory" ] && [ -d "$temporary_directory" ]; then
    rm -rf "$temporary_directory"
  fi
}
trap cleanup EXIT HUP INT TERM

migra migrate --dir db/migrations
migra status --dir db/migrations

temporary_directory=$(mktemp -d "${TMPDIR:-/tmp}/todo-backend-realworld.XXXXXX")
spec_directory="$temporary_directory/realworld"
git clone --quiet https://github.com/realworld-apps/realworld.git "$spec_directory"
git -C "$spec_directory" checkout --quiet "$REALWORLD_SPEC_REV"

DATABASE_URL="$DATABASE_URL" PORT="$PORT" JWT_SECRET="$JWT_SECRET" \
  dune exec ./bin/main.exe >"$temporary_directory/server.log" 2>&1 &
server_pid=$!

attempt=0
until curl --fail --silent --show-error \
  "http://localhost:$PORT/health/ready" >/dev/null; do
  attempt=$((attempt + 1))
  if ! kill -0 "$server_pid" >/dev/null 2>&1; then
    cat "$temporary_directory/server.log" >&2
    echo "API process exited before becoming ready" >&2
    exit 1
  fi
  if [ "$attempt" -ge 30 ]; then
    cat "$temporary_directory/server.log" >&2
    echo "API did not become ready" >&2
    exit 1
  fi
  sleep 1
done

(
  cd "$spec_directory/specs/api"
  HOST="http://localhost:$PORT" ./run-api-tests-hurl.sh
)

echo "PostgreSQL-backed RealWorld specification tests passed."

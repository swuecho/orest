#!/bin/sh
# Exercise orchestration without Docker, PostgreSQL, or an installed OPAM switch.
set -eu
cd "$(dirname "$0")/.."
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
mkdir "$fixture/bin"
export WORKFLOW_LOG="$fixture/calls"
export PATH="$fixture/bin:$PATH"
unset DATABASE_URL PORT PUBLIC_TODOS_URL INTERFACE
# Node is not needed for these orchestration checks, and the client generator is not
# part of the sandboxed test inputs, so skip the TypeScript refresh explicitly.
export DOCTOR_SKIP_CLIENT=1

cat > "$fixture/bin/opam" <<'MOCK'
#!/bin/sh
printf 'opam %s\n' "$*" >> "$WORKFLOW_LOG"
case "$*" in
  *'-- --database') exit "${DATABASE_FAILURE:-0}" ;;
  *'sh migra') exit "${MISSING_MIGRA:-0}" ;;
  *'exec --no-build'*check_environment.exe*) exit "${CONFIG_FAILURE:-0}" ;;
  *'migra migrate'*) exit "${MIGRATION_FAILURE:-0}" ;;
  *--watch*)
    printf 'watch port=%s url=%s\n' "$PORT" "$PUBLIC_TODOS_URL" >> "$WORKFLOW_LOG" ;;
esac
MOCK
cat > "$fixture/bin/docker" <<'MOCK'
#!/bin/sh
printf 'docker %s\n' "$*" >> "$WORKFLOW_LOG"
exit "${DOCKER_FAILURE:-0}"
MOCK
chmod +x "$fixture/bin/"*

contains() { grep -F -- "$1" "$WORKFLOW_LOG" >/dev/null; }
absent() { if contains "$1"; then echo "Unexpected call: $1" >&2; exit 1; fi; }
reset_log() { : > "$WORKFLOW_LOG"; }

reset_log
PORT=19081 sh scripts/dev.sh > "$fixture/output" 2>&1
contains 'docker compose up --detach --wait --wait-timeout 60 db'
contains 'migra migrate --dir db/migrations'
contains 'watch port=19081 url=http://localhost:19081/todos'
awk '/docker compose up/ { db=NR } /migra migrate/ { migration=NR }
     /--watch/ { watch=NR } END { exit !(db < migration && migration < watch) }' "$WORKFLOW_LOG"

reset_log
DATABASE_URL=postgresql://example.test/custom DOCKER_FAILURE=1 \
  PORT=19082 PUBLIC_TODOS_URL=https://api.test/todos \
  sh scripts/dev.sh > "$fixture/output" 2>&1
absent 'docker '
contains 'migra migrate'
contains '--watch'
contains 'watch port=19082 url=https://api.test/todos'

reset_log
if MIGRATION_FAILURE=1 sh scripts/dev.sh > "$fixture/output" 2>&1; then
  echo 'A failed migration must prevent startup' >&2; exit 1
fi
absent '--watch'

reset_log
if CONFIG_FAILURE=1 sh scripts/dev.sh > "$fixture/output" 2>&1; then
  echo 'A failed preflight must prevent database changes' >&2; exit 1
fi
absent 'docker compose up'
absent 'migra migrate'
absent '--watch'

reset_log
if MISSING_MIGRA=1 sh scripts/dev.sh > "$fixture/output" 2>&1; then
  echo 'Missing migration tooling must prevent startup' >&2; exit 1
fi
absent 'docker compose up'
absent 'migra migrate'

reset_log
if DOCKER_FAILURE=1 sh scripts/dev.sh > "$fixture/output" 2>&1; then
  echo 'Unavailable Docker must prevent managed startup' >&2; exit 1
fi
absent 'migra migrate'
absent '--watch'

reset_log
if DATABASE_URL=postgresql://user:private-password@example.test/custom DATABASE_FAILURE=1 \
    sh scripts/doctor.sh > "$fixture/output" 2>&1; then
  echo 'Doctor must fail when database credentials do not work' >&2; exit 1
fi
contains 'check_environment.exe -- --database'
absent 'private-password'
if grep -F 'private-password' "$fixture/output" >/dev/null; then
  echo 'Doctor exposed credentials' >&2; exit 1
fi

reset_log
sh scripts/doctor.sh > "$fixture/output" 2>&1
contains 'check_environment.exe -- --database'
echo 'Development workflow checks passed.'

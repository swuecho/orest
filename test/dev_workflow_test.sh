#!/bin/sh
# Exercise orchestration without Docker, PostgreSQL, or an installed OPAM switch.
set -eu
cd "$(dirname "$0")/.."
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT HUP INT TERM
mkdir "$fixture/bin"
export WORKFLOW_LOG="$fixture/calls"
export PATH="$fixture/bin:$PATH"
unset DATABASE_URL PORT INTERFACE
# Node is not needed for these orchestration checks, and the client generator is not
# part of the sandboxed test inputs, so skip the TypeScript refresh explicitly.
export DOCTOR_SKIP_CLIENT=1

cat > "$fixture/bin/opam" <<'MOCK'
#!/bin/sh
printf 'opam %s\n' "$*" >> "$WORKFLOW_LOG"
case "$*" in
  *'-- --database') exit "${DATABASE_FAILURE:-0}" ;;
  *'sh qb-migrate') exit "${MISSING_MIGRATE:-0}" ;;
  *'exec --no-build'*check_environment.exe*) exit "${CONFIG_FAILURE:-0}" ;;
  *'qb-migrate up'*) exit "${MIGRATION_FAILURE:-0}" ;;
  *--watch*)
    printf 'watch port=%s\n' "$PORT" >> "$WORKFLOW_LOG" ;;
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
contains 'qb-migrate up -m db/migrations'
contains 'watch port=19081'
awk '/docker compose up/ { db=NR } /qb-migrate up/ { migration=NR }
     /--watch/ { watch=NR } END { exit !(db < migration && migration < watch) }' "$WORKFLOW_LOG"

reset_log
DATABASE_URL=postgresql://example.test/custom DOCKER_FAILURE=1 \
  PORT=19082 \
  sh scripts/dev.sh > "$fixture/output" 2>&1
absent 'docker '
contains 'qb-migrate up'
contains '--watch'
contains 'watch port=19082'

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
absent 'qb-migrate up'
absent '--watch'

reset_log
if MISSING_MIGRATE=1 sh scripts/dev.sh > "$fixture/output" 2>&1; then
  echo 'Missing migration tooling must prevent startup' >&2; exit 1
fi
absent 'docker compose up'
absent 'qb-migrate up'

reset_log
if DOCKER_FAILURE=1 sh scripts/dev.sh > "$fixture/output" 2>&1; then
  echo 'Unavailable Docker must prevent managed startup' >&2; exit 1
fi
absent 'qb-migrate up'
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

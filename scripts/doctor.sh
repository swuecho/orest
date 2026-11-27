#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
. ./scripts/dev_env.sh

case "${1-}" in
  '') check_database=1 ;;
  --preflight) check_database=0 ;;
  *) echo 'Usage: sh scripts/doctor.sh [--preflight]' >&2; exit 2 ;;
esac

failed=0
built=0
pass() { printf 'OK    %s\n' "$1"; }
warn() { printf 'WARN  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; failed=1; }

if command -v opam >/dev/null 2>&1; then
  pass 'OPAM is available'
  for tool in dune ocamlformat qb-migrate; do
    if opam exec -- sh -c 'command -v "$1" >/dev/null' sh "$tool" 2>/dev/null; then
      pass "$tool is available in the active switch"
    else
      fail "$tool is missing. Run: opam install . --deps-only --with-test --with-dev-setup (qb-migrate comes from the pinned qb repository; see docs/product/setup.md)"
    fi
  done
  if opam exec -- dune build --build-dir "${DOCTOR_BUILD_DIR:-_build_doctor}" \
      ./scripts/check_environment.exe ./bin/main.exe; then
    built=1
    pass 'Application dependencies compile'
    if ! opam exec -- dune exec --no-build \
        --build-dir "${DOCTOR_BUILD_DIR:-_build_doctor}" ./scripts/check_environment.exe; then
      failed=1
    fi
  else
    fail 'Build failed. Follow the compiler diagnostics; dependency setup is in docs/product/setup.md.'
  fi
else
  fail 'OPAM is missing. Install OPAM and follow docs/product/setup.md.'
fi

# The generated TypeScript client is not committed, so a working tree can keep a
# stale copy after the API contract changes. Refresh it here (and in `make dev`,
# which runs this script as a preflight) so the UI never compiles against an old
# contract. Backend-only setups without Node are only warned, not failed. Set
# DOCTOR_SKIP_CLIENT=1 to skip the refresh explicitly, e.g. in a backend-only CI job.
if [ "${DOCTOR_SKIP_CLIENT:-0}" = 1 ]; then
  if [ "$built" = 1 ]; then
    pass 'Skipped the TypeScript client refresh (DOCTOR_SKIP_CLIENT=1)'
  fi
elif [ "$built" = 1 ] && command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1; then
  if client_output=$(CLIENT_BUILD_DIR="${DOCTOR_BUILD_DIR:-_build_doctor}" \
      sh scripts/generate_client.sh 2>&1); then
    pass 'Generated TypeScript client matches the API contract'
  else
    fail 'Could not regenerate the TypeScript client. Run: make client'
    printf '%s\n' "$client_output" | sed 's/^/      /'
  fi
elif [ "$built" = 1 ]; then
  warn 'Node/npm not found; skipped the TypeScript client refresh. Install Node for UI work (make check-client).'
fi

if [ "$DEV_MANAGED_DB" = 1 ]; then
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    if docker info >/dev/null 2>&1; then
      pass 'Docker and Compose are ready'
    else
      fail 'Docker is unreachable. Start Docker Desktop/OrbStack, or export DATABASE_URL for an existing database.'
    fi
  else
    fail 'Docker Compose is missing. Install Docker, or export DATABASE_URL for an existing database.'
  fi
fi

if [ "$check_database" = 1 ] && [ "$built" = 1 ]; then
  # The application database adapter reads DATABASE_URL directly. No credentials
  # are placed in command arguments or included in diagnostics.
  if ! opam exec -- dune exec --no-build \
      --build-dir "${DOCTOR_BUILD_DIR:-_build_doctor}" \
      ./scripts/check_environment.exe -- --database; then
    failed=1
  fi
fi

if [ "$failed" = 0 ]; then
  pass 'Development checks passed'
else
  printf '\nFix the failures above, then rerun make doctor.\n'
fi
exit "$failed"

#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

# Run before sourcing defaults so doctor can distinguish a managed database from
# an explicitly supplied DATABASE_URL.
sh ./scripts/doctor.sh --preflight
. ./scripts/dev_env.sh

if [ "$DEV_MANAGED_DB" = 1 ]; then
  echo 'Starting the development database...'
  docker compose up --detach --wait --wait-timeout 60 db
fi

echo 'Applying pending migrations...'
opam exec -- migra migrate --dir db/migrations

printf '\nAPI docs: http://localhost:%s/docs\n' "$PORT"
echo 'The API restarts on edits. Ctrl-C stops the API; database data is retained.'
exec opam exec -- dune exec --build-dir "${DEV_BUILD_DIR:-_build_dev}" \
  --watch ./bin/main.exe

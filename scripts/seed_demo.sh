#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
. ./scripts/dev_env.sh

seed=db/seed/registry_demo.sql

if [ "$DEV_MANAGED_DB" = 1 ] && command -v docker >/dev/null 2>&1 &&
  docker compose version >/dev/null 2>&1; then
  echo 'Starting the development database...'
  docker compose up --detach --wait --wait-timeout 60 db
  echo 'Seeding registry demo data...'
  docker compose exec -T db psql -U todo -d todobackend -v ON_ERROR_STOP=1 -f - <"$seed"
elif command -v psql >/dev/null 2>&1; then
  echo 'Seeding registry demo data with psql...'
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f "$seed"
else
  echo 'Cannot seed: psql is not installed and the Compose database is unavailable.' >&2
  echo 'Start it with "docker compose up -d --wait db", install psql, or apply' >&2
  echo "db/seed/registry_demo.sql to $DATABASE_URL manually." >&2
  exit 2
fi

echo 'Registry demo data is in place. Re-running is safe; existing rows are kept.'

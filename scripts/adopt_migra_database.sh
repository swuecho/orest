#!/bin/sh
# One-time switch of a database migrated by migra to qb-migrate.
#
# migra recorded its history in public.schema_migrations; qb-migrate keeps its own in
# qb_migrations. This moves migra's table to the migra_archive schema (kept, not
# deleted) and records every file in db/migrations as applied with
# `qb-migrate baseline`, which refuses unless the database matches the migrations.
# A database qb-migrate already manages, or one migra never touched, is left alone.
#
#   DATABASE_URL=postgresql://... sh scripts/adopt_migra_database.sh [db/migrations]
#
# QB_MIGRATE names the qb-migrate executable (default: qb-migrate on the PATH).
set -eu

: "${DATABASE_URL:?set DATABASE_URL to the database to adopt}"
dir=${1:-db/migrations}
qb_migrate=${QB_MIGRATE:-qb-migrate}

state=$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc \
  "SELECT (to_regclass('public.schema_migrations') IS NOT NULL)::text || ' ' ||
          (to_regclass('public.qb_migrations') IS NOT NULL)::text")
case "$state" in
  'true false') ;;
  *' true')
    echo 'qb-migrate already manages this database; nothing to adopt.'
    exit 0
    ;;
  *)
    echo 'This database has no migra history; run qb-migrate up instead.'
    exit 0
    ;;
esac

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -c \
  'CREATE SCHEMA IF NOT EXISTS migra_archive;
   ALTER TABLE public.schema_migrations SET SCHEMA migra_archive;'
if ! "$qb_migrate" baseline -m "$dir"; then
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -c \
    'ALTER TABLE migra_archive.schema_migrations SET SCHEMA public;'
  echo 'Adoption refused: migra history restored; nothing else was changed.' >&2
  exit 1
fi
echo 'Adopted: qb-migrate now manages this database.'

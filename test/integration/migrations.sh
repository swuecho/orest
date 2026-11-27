#!/bin/sh
# Applies every migration to an empty test database, checks the tables they make and
# that qb-migrate recorded each one, then runs them again to show a second run applies
# nothing, and finally compares the database with the schema the queries are typed from.
# Migrations only go forward, so there is no rollback to test.
set -eu

: "${DATABASE_URL:=postgresql://orest:orest@localhost:5439/orest_test}"
export DATABASE_URL

database_name=${DATABASE_URL##*/}
database_name=${database_name%%\?*}
case "$database_name" in
  *test* | *integration*) ;;
  *)
    echo "Refusing to modify a database not named for testing: $DATABASE_URL" >&2
    exit 2
    ;;
esac

qb-migrate up -m db/migrations

counts=$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc \
  "SELECT count(*) FROM information_schema.tables
   WHERE table_schema = 'public'
     AND table_name IN
       ('app_users','registry_entries','registry_entry_versions','registry_entry_tags',
        'teams','team_members','projects','project_members','project_tags',
        'registry_entry_owners','registry_entry_watchers','registry_entry_stars',
        'registry_entry_comments','registry_activity','api_keys');
   SELECT count(*) FROM qb_migrations;")
if [ "$counts" != "15
6" ]; then
  echo "Expected 15 application tables and 6 recorded migrations; got:
$counts" >&2
  exit 1
fi

second_run=$(qb-migrate up -m db/migrations)
case "$second_run" in
  *applied*) echo "A second run applied migrations again:
$second_run" >&2; exit 1 ;;
esac

qb-migrate verify -m db/migrations

echo "Migration apply, rerun, and verify test passed."

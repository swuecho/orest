#!/bin/sh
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

migra migrate --dir db/migrations
migra rollback --dir db/migrations --all

tables_after_rollback=$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc \
  "SELECT count(*) FROM information_schema.tables
   WHERE table_schema = 'public'
     AND table_name IN
       ('app_users','registry_entries','registry_entry_versions','registry_entry_tags',
        'teams','team_members','projects','project_members','project_tags',
        'registry_entry_owners','registry_entry_watchers','registry_entry_stars',
        'registry_entry_comments','registry_activity','api_keys')")
if [ "$tables_after_rollback" != "0" ]; then
  echo "Expected no application tables after rollback, found $tables_after_rollback" >&2
  exit 1
fi

migra migrate --dir db/migrations

counts=$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc \
  "SELECT count(*) FROM information_schema.tables
   WHERE table_schema = 'public'
     AND table_name IN
       ('app_users','registry_entries','registry_entry_versions','registry_entry_tags',
        'teams','team_members','projects','project_members','project_tags',
        'registry_entry_owners','registry_entry_watchers','registry_entry_stars',
        'registry_entry_comments','registry_activity','api_keys');
   SELECT count(*) FROM schema_migrations;")
if [ "$counts" != "15
6" ]; then
  echo "Expected 15 application tables and 6 migrations after reapply; got:
$counts" >&2
  exit 1
fi

echo "Migration apply/rollback/reapply test passed."

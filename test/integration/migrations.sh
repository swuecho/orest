#!/bin/sh
set -eu

: "${DATABASE_URL:=postgresql://todo:todo@localhost:5439/todobackend_test}"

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
       ('todos','app_users','follows','articles','article_tags','favorites','comments',
        'registry_entries','registry_entry_versions','registry_entry_tags',
        'teams','team_members','projects','project_members','project_tags',
        'registry_entry_owners','registry_entry_watchers','registry_entry_stars',
        'registry_entry_comments','registry_activity')")
test "$tables_after_rollback" = "0"

migra migrate --dir db/migrations

counts=$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc \
  "SELECT count(*) FROM information_schema.tables
   WHERE table_schema = 'public'
     AND table_name IN
       ('todos','app_users','follows','articles','article_tags','favorites','comments',
        'registry_entries','registry_entry_versions','registry_entry_tags',
        'teams','team_members','projects','project_members','project_tags',
        'registry_entry_owners','registry_entry_watchers','registry_entry_stars',
        'registry_entry_comments','registry_activity');
   SELECT count(*) FROM schema_migrations;")
test "$counts" = "20
4"

echo "Migration apply/rollback/reapply test passed."

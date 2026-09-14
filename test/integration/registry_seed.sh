#!/bin/sh
set -eu

: "${DATABASE_URL:=postgresql://todo:todo@localhost:5439/todobackend_test}"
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

for command in psql migra; do
  if ! command -v "$command" >/dev/null 2>&1; then
    echo "Required command is missing: $command" >&2
    exit 127
  fi
done

migra migrate --dir db/migrations

# The seed is owned by the oldest app_users row, so make sure one exists.
if [ "$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc 'SELECT count(*) FROM app_users')" = "0" ]; then
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -c \
    "INSERT INTO app_users (email, username, password_hash)
     VALUES ('registry-seed@example.com', 'registry-seed', 'not-a-real-hash')"
fi

demo_names="'support-reply','code-review','summarize-thread','feature-flags','api-rate-limits','retry-policy','invoice-email','password-reset','release-notes'"

counts() {
  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc "
    SELECT
      (SELECT count(*) FROM registry_entries e WHERE e.name IN ($demo_names))
      || ' ' ||
      (SELECT count(*) FROM registry_entry_versions v
         JOIN registry_entries e ON e.id = v.entry_id
        WHERE e.name IN ($demo_names))
      || ' ' ||
      (SELECT count(*) FROM registry_entry_tags t
         JOIN registry_entries e ON e.id = t.entry_id
        WHERE e.name IN ($demo_names))"
}

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -f db/seed/registry_demo.sql >/dev/null

first=$(counts)
if [ "$first" != "9 14 7" ]; then
  echo "Unexpected demo counts after first apply: $first (expected 9 14 7)" >&2
  exit 1
fi

# Re-running must not change anything.
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q -f db/seed/registry_demo.sql >/dev/null
second=$(counts)
if [ "$second" != "9 14 7" ]; then
  echo "Seed is not idempotent: $second (expected 9 14 7)" >&2
  exit 1
fi

mismatches=$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc "
  SELECT count(*) FROM registry_entry_versions v
    JOIN registry_entries e ON e.id = v.entry_id
   WHERE e.name IN ($demo_names)
     AND v.content_hash <> encode(sha256(convert_to(v.content, 'UTF8')), 'hex')")
if [ "$mismatches" != "0" ]; then
  echo "Seeded content hashes do not match the stored config: $mismatches mismatches" >&2
  exit 1
fi

# The canonical project tag catalogue is seeded alongside the entries.
catalogue=$(psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -Atqc "
  SELECT count(*) || ' ' || count(*) FILTER (WHERE t.protected)
  FROM project_tags t
  JOIN projects p ON p.id = t.project_id
  WHERE p.slug = 'default' AND t.name IN ('dev', 'staging', 'prod')")
if [ "$catalogue" != "3 1" ]; then
  echo "Demo tag catalogue is incomplete: $catalogue (expected 3 1)" >&2
  exit 1
fi

echo "Registry demo seed test passed: 9 entries, 14 versions, 7 tags, 3 catalogue tags, idempotent."

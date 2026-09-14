# Registry demo data

`registry_demo.sql` inserts a set of prompts, configs, and templates with realistic
version history and tags. It is meant for local development, screenshots, and manual
testing of the registry UI. The entries live in the shared `default` project, and the
tag catalogue (`dev`, `staging`, `prod`, with `prod` protected) is seeded alongside
them, so the canonical project-scoped routes
(`/api/projects/:project/entries…` and `/api/projects/:project/tags`) expose the
demo without extra setup.

```text
prompt    support-reply      3 versions   prod -> v3, staging -> v2
prompt    code-review        2 versions   prod -> v2
prompt    summarize-thread   1 version
config    feature-flags      2 versions   prod -> v2, dev -> v1
config    api-rate-limits    1 version    prod -> v1
config    retry-policy       1 version
template  invoice-email      2 versions   prod -> v2
template  password-reset     1 version
template  release-notes      1 version
```

## Properties

- **Idempotent and additive.** Re-running never changes existing rows: entries
  conflict on `(kind, name)`, versions on `(entry_id, version_number)`, and tags on
  `(entry_id, tag)`. It is safe on a database that already has real entries.
- **Owner.** The data is attributed to the oldest `app_users` row, so register a user
  before seeding. New users join the shared `default` project through the workspace's
  default-project provisioning, and the seed also adds every existing user to it.
- **Hashes.** Each version's `content_hash` is computed in Postgres
  (`encode(sha256(convert_to(content, 'UTF8')), 'hex')`), matching the server's
  SHA-256, so the "save only on content diff" rule behaves correctly on the seeded
  data.

## Apply

```sh
make seed-demo
```

or directly:

```sh
sh scripts/seed_demo.sh
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f db/seed/registry_demo.sql
```

`make seed-demo` starts the Compose database when `DATABASE_URL` is unset and seeds
through it; otherwise it uses `psql` against the supplied `DATABASE_URL`.

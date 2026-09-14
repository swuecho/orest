# Registry plan: config, template, and prompt management

Status: **implemented**. Decisions: lives inside the existing app (reuses
`app_users`/JWT auth); tags are **free-form** (no managed tag vocabulary);
resolve with an unassigned tag returns 404; any authenticated user may read and
write; description-only edits do not create a version; one table with a `kind`
discriminator; secrets out of scope for v1.

Implementation notes:

- Domain: `Entry_id`, `Entry_kind`, `Entry_name`, `Entry_format`, `Entry_content`
  (SHA-256), `Entry`, `Entry_version`, `Tag_name`, `Tag_assignment`, `Entry_filter`.
- Port: `Entry_port` (entries, versions, tags, assignments in one aggregate).
- Application: `Entry_service` implements the append-only save rule.
- Infrastructure: `Postgres_entry_repository`; registry SQL in `db/queries.sql`
  and the `20260912000000_registry_schema.sql` migration.
- HTTP: `todo_backend_registry_web` (`Registry_dto`, `Registry_controller`).
- Tests: `test/registry_test.ml` covers create/save/no-op/conflict, tags,
  resolution, authorization, and metadata edits over the in-memory ports; the
  integration migration test includes the registry tables.
- `lib/infrastructure/queries.ml{,i}` (and `sqlc_runtime.ml{,i}`) are generated
  by `sqlc-ocaml` from `db/schema.sql` and `db/queries.sql`; see
  [sqlc-generation.md](sqlc-generation.md). Do not edit them by hand.

This document plans a new feature slice, `registry`, that manages named
config, template, and prompt documents. Two capabilities drive the design:

1. Users can define environment tags such as `prod`, `staging`, and `dev`.
2. Every save that changes content creates an immutable new version.

The feature follows the existing [feature-slice
architecture](feature-slice-architecture.md) and the [dependency and directory
guide](dependency-and-directory-guide.md). It is a new slice next to `todo` and
`realworld`; existing slices are not modified except for composition wiring.

## 1. Concepts

```text
Entry            a named unit of content, typed by kind: config | template | prompt
Entry_version    one immutable snapshot of an entry's content, authored by a user
Tag              a free-form label such as prod, staging, or dev
Tag_assignment   "for entry E, tag T currently resolves to version V"

Tags are free-form: they are created implicitly by assigning them to an entry,
not through a separate tag registry. A tag name is normalized (trimmed,
lowercased) and may be reused across entries independently.
```

An **entry** is the stable identity (`kind` + `name`, e.g. `prompt` /
`support-reply`). Content lives only in **versions**. A **tag** is an
environment pointer: assigning `prod` to version 3 of an entry means "prod
currently serves version 3". Promotion and rollback are tag moves; history is
never rewritten.

Resolution rule:

```text
tag supplied and assigned   -> that version
tag supplied, not assigned  -> 404 (or the entry's default; see open questions)
no tag supplied             -> newest version
```

## 2. Data model

New migration `db/migrations/<timestamp>_registry_schema.sql`, mirrored into
`db/schema.sql` (the sqlc snapshot) and `db/queries.sql`.

```sql
CREATE TABLE registry_entries (
  id         BIGSERIAL PRIMARY KEY,
  kind       TEXT NOT NULL CHECK (kind IN ('config', 'template', 'prompt')),
  name       TEXT NOT NULL,
  description TEXT,
  created_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE (kind, name)
);

CREATE TABLE registry_entry_versions (
  id             BIGSERIAL PRIMARY KEY,
  entry_id       BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  version_number INTEGER NOT NULL,
  content        TEXT NOT NULL,
  content_hash   TEXT NOT NULL,          -- SHA-256 hex of content
  format         TEXT NOT NULL DEFAULT 'text'
                 CHECK (format IN ('text', 'json', 'yaml', 'markdown')),
  message        TEXT,                   -- optional commit note
  author_id      BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE (entry_id, version_number)
);

CREATE TABLE registry_entry_tags (
  entry_id    BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  tag         TEXT NOT NULL,               -- normalized free-form tag
  version_id  BIGINT NOT NULL REFERENCES registry_entry_versions(id) ON DELETE CASCADE,
  assigned_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  assigned_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (entry_id, tag)
);

CREATE INDEX registry_entries_kind_name_idx ON registry_entries(kind, name);
CREATE INDEX registry_entry_versions_entry_idx
  ON registry_entry_versions(entry_id, version_number DESC);
CREATE INDEX registry_entry_tags_tag_idx ON registry_entry_tags(tag);
```

Design notes:

- `UNIQUE (kind, name)` scopes identity per kind, so a `config` and a
  `template` may share a name.
- `UNIQUE (entry_id, version_number)` and the append-only write path guarantee
  a gap-free history; version numbers are never reused.
- `PRIMARY KEY (entry_id, tag)` makes a tag resolve to at most one version per
  entry. Tags are free-form text; there is no foreign key to a tag table.
- `content_hash` is stored so diff detection is a comparison, not a re-hash of
  the current row. Reverting to older content still creates a new version
  (hashes are not unique).
- All writes to an entry and its versions happen in one transaction. Tag
  assignment is a separate, small transaction.

## 3. Save semantics (the core rule)

`Save(entry, content, format, message, base_version?)`:

1. Begin transaction and lock the entry row (`SELECT ... FOR UPDATE`) so
   concurrent saves serialize.
2. Load the newest version.
3. If `base_version` is provided and differs from the newest version number,
   fail with `409 Conflict` (optimistic concurrency; prevents lost updates).
4. Compute `hash = SHA-256(content)`. If `hash` equals the newest version's
   `content_hash`, insert nothing and return the existing version with
   `created = false` (idempotent save).
5. Otherwise insert `version_number = newest + 1` with the current user as
   author, bump `registry_entries.updated_at`, and return it with
   `created = true`.

Creating an entry creates version 1 in the same transaction.

This yields:

- No version is created for a no-op save, matching "on save if content diff".
- Every version records `author_id` and `created_at`, satisfying "each user
  change".
- Rollback = save an old version's content again (new version) or move a tag.
- Reading history is read-only.

## 4. HTTP API

Registry routes are project-scoped: `/api/projects/:project/entries…` and the
per-project tag catalogue `/api/projects/:project/tags`, which avoids colliding
with the existing RealWorld `GET /api/tags`. The earlier flat `/api/registry…`
alias was removed once `ui/` moved to the project routes. Every endpoint requires
an authenticated user and declares a standard HTTP **bearer** security scheme
(`Authorization: Bearer <jwt>`), verified with the same JWT as RealWorld.
RealWorld routes keep the RealWorld `Token` scheme for specification
compatibility.

```text
Tag catalogue
  GET    /api/projects/:project/tags           list the project's tags
  PUT    /api/projects/:project/tags/:tag      upsert display name, color, protected, position
  DELETE /api/projects/:project/tags/:tag      delete a tag from the catalogue

Entries
  GET    /api/projects/:project/entries        list/filter: ?kind=&tag=&q=&limit=&offset=
  POST   /api/projects/:project/entries        create entry + version 1
  GET    /api/projects/:project/entries/:id    entry metadata + latest version + tags
  PATCH  /api/projects/:project/entries/:id    update description only (no version)
  DELETE /api/projects/:project/entries/:id    delete entry and all versions

Versions
  GET    /api/projects/:project/entries/:id/versions            list versions (newest first)
  GET    /api/projects/:project/entries/:id/versions/:number    get one version
  POST   /api/projects/:project/entries/:id/versions            save; creates a version iff content differs
  GET    /api/projects/:project/entries/:id/resolve?tag=prod    resolve content via tag (or latest)

Tag assignment
  PUT    /api/projects/:project/entries/:id/tags/:tag     assign/move tag to a version { version }
  DELETE /api/projects/:project/entries/:id/tags/:tag     unassign tag from entry
```

Save request:

```json
{ "content": "...", "format": "text", "message": "fix wording", "base_version": 3 }
```

Save response:

```json
{
  "entry_id": 12,
  "version": 4,
  "created": true,
  "content_hash": "…",
  "author_id": 7,
  "created_at": "2026-…"
}
```

`created: false` plus the existing version number communicates a no-op save
without an error, so clients can distinguish "saved" from "nothing changed".

## 5. Code layout

New files, following the existing naming and layering rules.

```text
lib/domain/
  entry_id.ml            opaque id
  entry_kind.ml          config | template | prompt
  entry_name.ml          validated name
  entry_format.ml        text | json | yaml | markdown
  entry_content.ml       opaque content + content_hash
  entry.ml               { id; kind; name; description; timestamps }
  entry_version.ml       { id; entry_id; number; content; hash; format;
                           message; author_id; created_at }
  tag_name.ml            validated, normalized free-form tag
  tag_assignment.ml      { tag; version_id; version_number; assigned_by; assigned_at }
  entry_filter.ml        { kind; tag; query; pagination }

lib/ports/
  entry_port.ml          entries, versions, tags, and assignments
                         (one aggregate's capabilities)

lib/application/
  entry_service.ml/.mli  create, get, list, patch, delete,
                         list_versions, get_version, save, resolve,
                         list_tags, assign, unassign, delete_tag
  (register it in todo_backend_application.ml)

lib/web/registry/
  registry_dto.ml        wire types, validation, schemas, conversions, codecs
  registry_controller.ml endpoints and route composition
  dune                   library todo_backend_registry_web

lib/infrastructure/
  postgres_entry_repository.ml   implements Entry_port

db/
  migrations/<timestamp>_registry_schema.sql
  schema.sql, queries.sql
```

Composition changes (the only edits to existing files):

- `lib/app/app.ml`: add `entries` to `App.ports`; build the one service;
  append `Registry_controller.endpoints` to `endpoints`.
- `lib/app/app.mli`: add `entries` to the exposed `ports` record.
- `lib/app/dune`: add `todo_backend_registry_web`.
- `bin/main.ml`: construct the PostgreSQL adapter into `App.ports`.
- `lib/application/todo_backend_application.ml`: export `Entry_service`.
- `db/schema.sql` / `db/queries.sql`: populated for the registry tables and
  regenerated with `sqlc generate` (see [sqlc-generation.md](sqlc-generation.md)).
- New migration only; the initial migration is immutable.
- `docs/product/README.md`: link this plan.

Domain values stay opaque where the architecture requires it: `Entry_id`,
`Entry_name`, `Entry_kind`, `Entry_format`, `Entry_content`, and `Tag_name` are
validated at DTO/service boundaries and decoded from trusted rows in the
adapter.

## 6. Port contracts (sketch)

```ocaml
(* lib/ports/entry_port.mli *)
type t = {
  list : Entry_filter.t -> Entry.t list App_effect.t;
  find : Entry_id.t -> Entry.t option App_effect.t;
  create : new_entry -> (Entry.t * Entry_version.t) App_effect.t;  (* + version 1 *)
  update_description : Entry_id.t -> string option -> Entry.t option App_effect.t;
  delete : Entry_id.t -> unit App_effect.t;
  list_versions : Entry_id.t -> Entry_version.t list App_effect.t;
  find_version : Entry_id.t -> int -> Entry_version.t option App_effect.t;
  save : save -> save_outcome App_effect.t;                        (* diff logic *)
  resolve : Entry_id.t -> Tag_name.t option -> Entry_version.t option App_effect.t;
  list_assignments : Entry_id.t -> Tag_assignment.t list App_effect.t;
  assign : Entry_id.t -> Tag_name.t -> int64 -> User_id.t -> unit App_effect.t;
  unassign : Entry_id.t -> Tag_name.t -> unit App_effect.t;
  list_tags : unit -> Tag_name.t list App_effect.t;                (* distinct in use *)
  delete_tag : Tag_name.t -> unit App_effect.t;                    (* all entries *)
}
```

`new_entry` carries `kind`, `name`, `description`, `content`, `format`,
`message`, and `author_id`. `save` carries `entry_id`, `content`, `format`,
`message`, `author_id`, and optional `base_version`; `save_outcome` distinguishes
`Saved {version; created}`, `Stale current`, and `Entry_missing`. The
append-and-compare transaction lives entirely in the adapter; the service maps
`Stale`/`Entry_missing` to `Conflict`/`Not_found`. `assign` takes the resolved
version row id so the service can validate the version first.

The service owns authorization and orchestration. For the first iteration any
authenticated user may read and write; `created_by` and `author_id` are
recorded so per-owner or per-team policy can be added later.

## 7. Validation rules

- Tag name: trimmed, lowercased, non-empty, `[a-z0-9._-]`, length ≤ 64. Tags
  are free-form and need not exist beforehand.
- Content: non-empty; an optional size cap (reuse `MAX_JSON_BODY_BYTES`
  semantics) so large blobs cannot exhaust the pool.
- `format = json` optionally validates that content parses as JSON; a warning
  rather than a hard error is a possible later refinement.
- `message` and `description`: bounded length.
- `version` in a tag assignment must exist and belong to the entry.

Validation is pure and lives in the DTO; the service only re-checks
cross-row facts (existence, ownership, tag membership).

## 8. Testing

Implemented in `test/registry_test.ml` over the in-memory ports:

- **Router flows** through `Harness` and `Fake_ports`: create, changed save,
  no-op save, stale `baseVersion` conflict, newest-first version list, tag
  assignment, resolve-by-tag, unassigned-tag 404, tag list/delete, missing-token
  401, duplicate-entry 409, and description-only edits keeping the version count.
- **Migration**: `test/integration/migrations.sh` now includes the registry
  tables in its apply/rollback/reapply counts.

Pending (requires PostgreSQL):

- A live concurrency test that races two saves and asserts gap-free version
  numbers, plus a live tag-move transaction test.

Done: `lib/infrastructure/queries.ml{,i}` are regenerated by `sqlc generate`
(see [sqlc-generation.md](sqlc-generation.md)).

## 9. Delivery phases

1. **Schema + queries**: migration, `schema.sql`, `queries.sql`, plus the
   generated modules (done).
2. **Domain**: opaque ids and value types, `Entry`, `Entry_version`,
   `Tag_name`, `Tag_assignment`, `Entry_filter` (done).
3. **Port + adapter**: `Entry_port` and the PostgreSQL repository with the
   append-only save transaction (done).
4. **Service**: `Entry_service` with the save/diff rule, resolution, and tag
   operations (done).
5. **HTTP slice**: `registry_dto`, `registry_controller`, route composition
   (done).
6. **Composition**: wired into `App`, `bin/main.ml`, and `Fake_ports` (done).
7. **Client + OpenAPI**: `openapi.json` includes the registry paths and schemas;
   regenerate the TypeScript client if the feature should ship to `client/`
   (pending).

## 10. Open questions (resolve before implementation)

Resolved during planning: free-form tags; `404` on an unassigned tag; any
authenticated user may read and write; description-only edits do not create a
version; one table with a `kind` discriminator; secrets out of scope.

Still open (non-blocking for v1):

1. **Consumer auth.** The registry uses standard bearer JWTs. Runtime consumers
   may later need a separate read-only service token.
2. **Retention.** Keep all versions forever (v1 default) or add a retention
   policy.

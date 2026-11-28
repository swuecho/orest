# Phase 2 implementation plan: collaborative entries

Status: **implemented**. Phase 2 of [teams, projects, and collaborative
entries](../product/team-and-projects-design.md). Entry `visibility`, `status`, and
archival shipped with phase 1; this phase adds **owners, watching, stars,
comments, and the activity feed**.

Read alongside the [design](../product/team-and-projects-design.md) (section 6) and the
[phase 1 plan](phase-1-tenancy-plan.md).

## Scope

In:

- `registry_entry_owners`, `registry_entry_watchers`, `registry_entry_stars`
  (per-user entry relationships).
- `registry_entry_comments` (one level of replies, optional version anchor,
  resolve state).
- `registry_activity` (append-only audit + feed), written by registry mutations.
- HTTP + UI for each.

Out (phases 3–4): notifications delivery (email/webhooks), approvals and change
requests, project API tokens, per-project retention.

## Data model

New migration `db/migrations/20260927000000_collaboration_schema.sql`:

```sql
CREATE TABLE registry_entry_owners (
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  user_id  BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  added_by BIGINT REFERENCES app_users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (entry_id, user_id)
);

CREATE TABLE registry_entry_watchers (   -- same shape, no added_by
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  user_id  BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (entry_id, user_id)
);

CREATE TABLE registry_entry_stars (      -- same shape
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  user_id  BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (entry_id, user_id)
);

CREATE TABLE registry_entry_comments (
  id BIGSERIAL PRIMARY KEY,
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  version_number INTEGER,               -- optional version anchor
  parent_id BIGINT REFERENCES registry_entry_comments(id) ON DELETE CASCADE,
  author_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  edited_at TIMESTAMPTZ,
  resolved_at TIMESTAMPTZ,
  resolved_by BIGINT REFERENCES app_users(id) ON DELETE SET NULL
);

CREATE TABLE registry_activity (
  id BIGSERIAL PRIMARY KEY,
  project_id BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  entry_id BIGINT REFERENCES registry_entries(id) ON DELETE CASCADE,
  actor_id BIGINT REFERENCES app_users(id) ON DELETE SET NULL,
  verb TEXT NOT NULL,                   -- entry.created, version.saved, …
  summary TEXT NOT NULL,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX registry_entry_comments_entry_idx ON registry_entry_comments(entry_id, id);
CREATE INDEX registry_entry_stars_user_idx ON registry_entry_stars(user_id);
CREATE INDEX registry_activity_project_idx ON registry_activity(project_id, id DESC);
CREATE INDEX registry_activity_entry_idx ON registry_activity(entry_id, id DESC);
```

`metadata` is read as `metadata::text` in queries and kept as an opaque string in
the domain until a real consumer needs it.

## Ports and services

`Entry_port` gains per-entry relationships and feeds (all project-scoped through
the entry):

```ocaml
val list_owners : Entry_id.t -> User_id.t list App_effect.t
val add_owner : Entry_id.t -> User_id.t -> User_id.t -> unit App_effect.t      (* added_by *)
val remove_owner : Entry_id.t -> User_id.t -> unit App_effect.t
val list_watchers : Entry_id.t -> User_id.t list App_effect.t
val watch : Entry_id.t -> User_id.t -> unit App_effect.t
val unwatch : Entry_id.t -> User_id.t -> unit App_effect.t
val star : Entry_id.t -> User_id.t -> unit App_effect.t
val unstar : Entry_id.t -> User_id.t -> unit App_effect.t
val list_comments : Entry_id.t -> Entry_comment.t list App_effect.t
val create_comment : new_comment -> Entry_comment.t App_effect.t
val update_comment : Entry_id.t -> int64 -> string -> Entry_comment.t option App_effect.t
val delete_comment : Entry_id.t -> int64 -> unit App_effect.t
val list_activity : Project_id.t -> Entry_id.t option -> Activity.t list App_effect.t
val entry_view : Entry_id.t -> User_id.t -> entry_view App_effect.t   (* owners, watchers, starred, comment count *)
```

`Entry_service` gains `owners`/`watching`/`comments`/`activity` methods and
`capabilities` per entry (edit needs `member`+; owner/watcher changes need
`member`+; comment resolve needs `admin`+ or the comment author).

Activity is written by the **adapter**, inside the same transaction as the
mutation that produces it, so the log cannot diverge from state. Verbs:
`entry.created`, `entry.updated`, `entry.archived`, `version.saved`,
`tag.assigned`, `tag.unassigned`, `comment.created`, `owner.added`,
`owner.removed`.

## HTTP

```text
GET    /api/projects/:project/activity                      ?entry=&limit=&offset=
GET    /api/projects/:project/entries/:id/activity
GET    /api/projects/:project/entries/:id/owners
PUT    /api/projects/:project/entries/:id/owners/:user
DELETE /api/projects/:project/entries/:id/owners/:user
PUT    /api/projects/:project/entries/:id/watch
DELETE /api/projects/:project/entries/:id/watch
PUT    /api/projects/:project/entries/:id/star
DELETE /api/projects/:project/entries/:id/star
GET    /api/projects/:project/entries/:id/comments
POST   /api/projects/:project/entries/:id/comments          { body, version?, parentId? }
PATCH  /api/projects/:project/comments/:comment             { body }
DELETE /api/projects/:project/comments/:comment
POST   /api/projects/:project/comments/:comment/resolve
POST   /api/projects/:project/comments/:comment/unresolve
```

Entry detail gains `owners`, `watchers`, `starred`, `commentCount`; the entry
list gains a `starred` filter.

## UI

- Entry page tabs: **Content / Versions / Comments / Activity**; owner and
  watcher controls in the sidebar; star toggle in the header.
- Entries list: **Starred** quick filter.
- Activity timeline on the project settings or a project "Activity" page.

## Delivery steps

1. ✅ Schema + queries + migration test (this plan's data model).
2. ✅ Activity: adapter emission, port/service, HTTP, tests.
3. ✅ Comments: port/service/adapter, HTTP, tests.
4. ✅ Owners, watching, stars: port/service/adapter, HTTP, tests.
5. ✅ UI: star/watch, owners/watchers, comment composer, activity timeline,
   starred filter.
6. ✅ Docs + seed refresh (owners seeded; plan updated).

## Verification

`dune build @all @runtest @fmt`; `test/integration/migrations.sh` (20 tables, 4
migrations); the registry router suite; live API smoke test; UI typecheck,
build, and a headless-Chrome pass.

## Progress

- ✅ **Schema + queries** — `20260927000000_collaboration_schema.sql` adds the
  five tables; `schema.sql`/`queries.sql` mirror them; `migrations.sh` now
  expects 20 tables and 4 migrations. Verified apply → rollback `--all` →
  reapply on `orest_test` and applied to the dev database. The generated
  modules carry the owner/watcher/star/comment/activity queries; each query
  shape executes against the live schema.
- ✅ **Activity feed** — the adapter emits `entry.created`, `version.saved`,
  `entry.updated`/`entry.archived`, and `tag.assigned`/`tag.unassigned` inside
  the same transaction as the mutation. `Entry_service.list_activity` enforces
  project `View` (and private-entry visibility), and the project/entry feeds are
  served at `GET /api/projects/:project/activity` and
  `/entries/:id/activity`. The router suite covers ordering and the entry
  filter; a live smoke test recorded all four verbs newest-first, with `404`
  for a non-member.
- ✅ **Comments** — `Entry_comment` domain, port/adapter CRUD with an optional
  version anchor and resolve state, and `Entry_service` rules: `member`+ to
  comment, author-only edits, author-or-`admin`+ deletes and resolution. HTTP is
  `…/entries/:id/comments` plus `…/comments/:comment[/resolve|/unresolve]`;
  `comment.created` joins the feed. The router suite covers author/outsider
  rules and resolve toggling; a live smoke test passed all six routes.
- ✅ **Owners, watching, stars** — port/adapter methods for each, plus
  `owners`/`watchers`/`starred`/`commentCount` on the entry detail and a
  `?starred=true` list filter (scoped to the caller). The creator becomes an
  owner on create; owner changes emit `owner.added`/`owner.removed`. Watch and
  star are per-user and need only `View`. Because the endpoint framework's
  `PUT` requires a body, adds use `POST` and removes use `DELETE`
  (`…/owners/:user`, `…/watch`, `…/star`). The router suite and a live smoke test
  cover all of it.
- ✅ **UI** — the entry page gains a star toggle and watch toggle in the header,
  owner and watcher chips (with add/remove) in the sidebar, a **Discussion**
  card (composer, inline edit, resolve/unresolve, delete) and an **Activity**
  timeline. The entries list gains a **Starred only** filter. The seed now
  populates an owner per demo entry. Verified with headless Chrome: star/watch
  toggles, comment create/resolve, and the starred filter all render with no
  runtime errors.

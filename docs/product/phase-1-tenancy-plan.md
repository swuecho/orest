# Phase 1 implementation plan: tenancy, projects, and authorization

Status: **ready to implement**. Phase 1 of [teams, projects, and collaborative
entries](team-and-projects-design.md). Read the design first; this document is
the execution checklist.

Locked decisions (from the design's open questions):

- Keep both **team** and **project**; a team owns projects.
- Shared **`default`** team/project preserves today's shared visibility; new
  users are provisioned lazily.
- **Protected tags** (not a separate environment entity).
- Hard delete is `admin`+; editors may archive. `require_approval_for_protected`
  defaults off.
- Slugs are **globally unique**.

## Scope

In:

- `teams`, `team_members`, `projects`, `project_members`, `project_tags`.
- `registry_entries` gains `project_id`, `visibility`, `status`, `archived_at`;
  uniqueness becomes `(project_id, kind, name)`.
- Domain, port, service, adapter, and HTTP slice for the workspace.
- Authorization enforced in `Entry_service`; project-scoped routes; legacy
  `/api/registry` alias against the caller's default project.
- UI: project switcher, project/team pages, members, tag catalogue, scoped entry
  routes.

Out (phases 2–4): owners, stars, watching, comments, activity feed, change
requests, project tokens. Phase 1 ships the columns and routes they need later,
but no behaviour.

## 1. Migration

New file `db/migrations/20260920000000_workspace_and_projects.sql` (timestamp
after the registry migration; migrations are immutable so this is additive).
Plain statements only — no `DO` blocks — so the `migra` splitter and the
apply/rollback test stay simple.

```sql
-- +migrate up
CREATE TABLE teams (
  id BIGSERIAL PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  is_personal BOOLEAN NOT NULL DEFAULT FALSE,
  created_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE team_members (
  team_id BIGINT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'viewer')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (team_id, user_id)
);

CREATE TABLE projects (
  id BIGSERIAL PRIMARY KEY,
  team_id BIGINT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  description TEXT,
  settings JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_by BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  archived_at TIMESTAMPTZ
);

CREATE TABLE project_members (
  project_id BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'viewer')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (project_id, user_id)
);

CREATE TABLE project_tags (
  project_id BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  display_name TEXT,
  color TEXT,
  protected BOOLEAN NOT NULL DEFAULT FALSE,
  position INTEGER NOT NULL DEFAULT 0,
  created_by BIGINT REFERENCES app_users(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (project_id, name)
);

ALTER TABLE registry_entries
  ADD COLUMN project_id BIGINT REFERENCES projects(id) ON DELETE CASCADE,
  ADD COLUMN visibility TEXT NOT NULL DEFAULT 'project'
    CHECK (visibility IN ('project', 'private')),
  ADD COLUMN status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'archived')),
  ADD COLUMN archived_at TIMESTAMPTZ;

-- Shared default team/project: only when users already exist. On a fresh
-- database every INSERT selects zero rows and the migration is a no-op.
INSERT INTO teams (slug, name, is_personal, created_by)
SELECT 'default', 'Default', FALSE, u.id
FROM app_users u
ORDER BY u.id
LIMIT 1
ON CONFLICT (slug) DO NOTHING;

INSERT INTO team_members (team_id, user_id, role)
SELECT t.id, u.id, 'admin'
FROM teams t
CROSS JOIN app_users u
WHERE t.slug = 'default'
ON CONFLICT DO NOTHING;

INSERT INTO projects (team_id, slug, name, description, created_by)
SELECT t.id, 'default', 'Default', 'Shared project for pre-existing entries',
       t.created_by
FROM teams t
WHERE t.slug = 'default'
ON CONFLICT (slug) DO NOTHING;

INSERT INTO project_members (project_id, user_id, role)
SELECT p.id, u.id, 'admin'
FROM projects p
CROSS JOIN app_users u
WHERE p.slug = 'default'
ON CONFLICT DO NOTHING;

UPDATE registry_entries
SET project_id = (SELECT id FROM projects WHERE slug = 'default')
WHERE project_id IS NULL;

ALTER TABLE registry_entries ALTER COLUMN project_id SET NOT NULL;

ALTER TABLE registry_entries DROP CONSTRAINT registry_entries_kind_name_key;
ALTER TABLE registry_entries
  ADD CONSTRAINT registry_entries_project_kind_name_key
  UNIQUE (project_id, kind, name);

-- Seed the tag catalogue from tags already in use; prod is protected.
INSERT INTO project_tags (project_id, name, protected, position)
SELECT DISTINCT e.project_id, t.tag, (t.tag IN ('prod', 'production')), 0
FROM registry_entry_tags t
JOIN registry_entries e ON e.id = t.entry_id
ON CONFLICT DO NOTHING;

CREATE INDEX registry_entries_project_idx
  ON registry_entries (project_id, updated_at DESC);
CREATE INDEX team_members_user_idx ON team_members (user_id);
CREATE INDEX project_members_user_idx ON project_members (user_id);

-- +migrate down
ALTER TABLE registry_entries DROP CONSTRAINT registry_entries_project_kind_name_key;
ALTER TABLE registry_entries
  ADD CONSTRAINT registry_entries_kind_name_key UNIQUE (kind, name);
ALTER TABLE registry_entries
  DROP COLUMN project_id,
  DROP COLUMN visibility,
  DROP COLUMN status,
  DROP COLUMN archived_at;
DROP TABLE project_tags;
DROP TABLE project_members;
DROP TABLE projects;
DROP TABLE team_members;
DROP TABLE teams;
```

Caveat: rollback with entries duplicated across projects can violate the restored
`(kind, name)` unique. The apply/rollback test runs on an empty database, so it is
unaffected; document it in the migration comment.

Also mirror the up section into `db/schema.sql` (the sqlc snapshot) and add the
new named queries to `db/queries.sql`. Update `test/integration/migrations.sh`:
add the five tables to the count list, expect `15` tables after reapply and `3`
rows in `schema_migrations`.

## 2. Domain (`lib/domain`)

New opaque/value types, following the existing style (`of_string` returning
`result`, no exceptions):

```text
team_id.ml            int64
team_slug.ml          normalized [a-z0-9-], <= 48, globally unique
team_role.ml          Owner | Admin | Member | Viewer  (+ rank)
team.ml               { id; slug; name; is_personal; created_by; created_at }
team_member.ml        { team_id; user_id; role; created_at }
project_id.ml         int64
project_slug.ml       normalized [a-z0-9-], <= 48, globally unique
project.ml            { id; team_id; slug; name; description; settings;
                        created_by; created_at; archived_at }
project_member.ml     { project_id; user_id; role; created_at }
project_tag.ml        { project_id; name : Tag_name.t; display_name; color;
                        protected; position }
capability.ml         View | Create_entry | Edit_entry | Delete_entry |
                        Move_tag | Move_protected_tag | Manage_tags |
                        Manage_members | Manage_project | Manage_team
access.ml             role -> Capability.t -> bool  (the section 3.1 matrix)
entry_visibility.ml   Project | Private
entry_status.ml       Active | Archived
```

`Entry` gains `project_id`, `visibility`, `status`, `archived_at`.
`Entry_filter` gains `project_id : Project_id.t` (required) and `status`,
`owner`, `starred_by`, `env` optional fields (only `status` is used in phase 1;
the rest are typed now, filtered later).

`Team_role` gets `rank : t -> int` and `max : t -> t -> t`; `Access` is a pure
function, unit-tested alone. Slug validation shares a helper with `Tag_name`
(same character class, different length cap).

## 3. Ports (`lib/ports`)

`workspace_port.mli`:

```ocaml
type new_team = { slug : Team_slug.t; name : string; created_by : User_id.t }
type new_project = {
  team_id : Team_id.t; slug : Project_slug.t; name : string;
  description : string option; created_by : User_id.t;
}

type t = {
  create_team : new_team -> (Team.t * Team_member.t) App_effect.t;
  find_team : Team_id.t -> Team.t option App_effect.t;
  find_team_by_slug : Team_slug.t -> Team.t option App_effect.t;
  list_teams_for_user : User_id.t -> Team.t list App_effect.t;
  update_team : Team_id.t -> string -> Team.t option App_effect.t;
  delete_team : Team_id.t -> unit App_effect.t;
  list_team_members : Team_id.t -> Team_member.t list App_effect.t;
  upsert_team_member : Team_id.t -> User_id.t -> Team_role.t -> unit App_effect.t;
  remove_team_member : Team_id.t -> User_id.t -> unit App_effect.t;
  team_role : User_id.t -> Team_id.t -> Team_role.t option App_effect.t;

  create_project : new_project -> (Project.t * Project_member.t) App_effect.t;
  find_project : Project_id.t -> Project.t option App_effect.t;
  find_project_by_slug : Project_slug.t -> Project.t option App_effect.t;
  list_projects_for_user : User_id.t -> Project.t list App_effect.t;
  update_project : Project_id.t -> update_project -> Project.t option App_effect.t;
  delete_project : Project_id.t -> unit App_effect.t;
  list_project_members : Project_id.t -> Project_member.t list App_effect.t;
  upsert_project_member : Project_id.t -> User_id.t -> Team_role.t -> unit App_effect.t;
  remove_project_member : Project_id.t -> User_id.t -> unit App_effect.t;
  project_role : User_id.t -> Project_id.t -> Team_role.t option App_effect.t;

  list_project_tags : Project_id.t -> Project_tag.t list App_effect.t;
  upsert_project_tag : Project_id.t -> Project_tag.t -> unit App_effect.t;
  delete_project_tag : Project_id.t -> Tag_name.t -> unit App_effect.t;

  ensure_default_project : User_id.t -> Project.t App_effect.t;
      (* lazy personal-team provisioning for a user with no membership *)
}
```

`Entry_port` changes:

- `new_entry` and `save` gain nothing (the repository resolves the project from
  the entry id), but `list`/`find`/`create` become project-aware:
  `list : Entry_filter.t`, `find : Entry_id.t`,
  `create : new_entry` where `new_entry` gains `project_id`,
  `update_metadata : Entry_id.t -> metadata_update -> Entry.t option`.
- Entries are addressed by numeric id everywhere; no name-based route or lookup.
- `list_tags`/`delete_tag` gain `Project_id.t`.
- `save`/`resolve`/versions/assignments are unchanged except that the service
  authorizes before calling them.

## 4. Application

`workspace_service.ml` — thin orchestration over `Workspace_port`, enforcing
`Access` for member/project management. `ensure_default_project` is called by the
registry controller path for a user with no memberships: create a personal team
(`slug = "u-" ^ user_id`, `is_personal = true`) and a `main` project, then return
it.

`access.ml` — `role -> Capability.t -> bool` and
`require : Team_role.t -> Capability.t -> (unit, App_error.t) result`. Add
`Forbidden` to `App_error` and map it to `403` in the error policy.

`entry_service.ml` — every method gains `~actor:User_id.t`; methods that operate
on an entry resolve the entry's project and check the role first:

```ocaml
val list : actor:User_id.t -> Entry_filter.t -> Entry.t list App_effect.t
val get : actor:User_id.t -> Entry_id.t -> view App_effect.t
val create : actor:User_id.t -> create_input -> view App_effect.t   (* project in input *)
val save : actor:User_id.t -> Entry_id.t -> save_input -> save_result App_effect.t
(* …same for update_metadata, delete, versions, resolve, assign, unassign,
   list_tags, delete_tag, archive *)
```

Private-entry visibility is a second check after role resolution:
`viewer`/`member` may read a `private` entry only if they are its creator or an
entry owner (owners arrive in phase 2, so phase 1 uses creator + admin/owner).

The service depends on `Workspace_port` only through a new
`Entry_service.create ~entries ~workspace ()`; composition passes both ports.

## 5. HTTP

New slice `lib/web/workspace/` (`workspace_dto.ml`, `workspace_controller.ml`,
`dune`). Routes from design section 9, minus comments/activity/owners/tokens.

`registry_controller.ml` moves to project-scoped routes:

```text
GET/POST   /api/projects/:project/entries
GET/PATCH/DELETE /api/projects/:project/entries/:entry   (:entry = name or id)
GET/POST   /api/projects/:project/entries/:entry/versions
GET        /api/projects/:project/entries/:entry/versions/:number
GET        /api/projects/:project/entries/:entry/resolve   (?env, ?tag alias)
PUT/DELETE /api/projects/:project/entries/:entry/tags/:tag
GET        /api/projects/:project/tags
DELETE     /api/projects/:project/tags/:tag
```

Legacy aliases keep the current client working: `/api/registry/...` resolves the
caller's default project (`ensure_default_project`) and reuses the same handlers.
Mark them `deprecated` in the OpenAPI document.

New endpoints: `GET /api/me`, team CRUD + members, project CRUD + members, tag
catalogue. Bearer auth is reused (`Authentication.bearer ~accept:["Bearer";
"Token"]`), RealWorld stays on the `Token` apiKey scheme.

## 6. Composition

- `lib/app/app.mli`/`app.ml`: `ports` gains `workspace : Workspace_port.t`; build
  the workspace service; add workspace endpoints; pass the workspace port into
  `Entry_service`.
- `bin/main.ml`: construct `Postgres_workspace_repository` and `Postgres_entry_repository`.
- `test/support/fake_ports.ml`: in-memory workspace (teams, members, projects,
  project tags, and `project_role`), plus `project_id` on fake entries.
- `lib/app/dune`: add `todo_backend_workspace_web`.

## 7. UI (`ui/`)

- `ProjectsContext` (or a `useProjects` hook) loaded from `GET /api/me`;
  `ProjectSwitcher` in `Layout`.
- Routes: `/projects/:project/entries`, `/projects/:project/entries/:name`,
  `/projects/:project/settings/{general,members,tags}`, `/teams/:team`.
- `EntriesPage`/`EntryPage` read the project slug from the route and call the
  project-scoped SDK endpoints.
- Permission-aware actions from `me.role` on the project (hide/disable + tooltip);
  a "View only" badge for viewers.
- Regenerate `client/src/generated` from the updated `openapi.json`.

## 8. Tests

- `test/access_test.ml`: the role × capability matrix and `Forbidden` mapping.
- `test/workspace_test.ml`: team/project CRUD, membership, `ensure_default_project`,
  effective-role max.
- `test/registry_test.ml` (extend): viewer cannot save; member cannot move a
  protected tag; admin can; a user outside project A gets `404`; `private`
  visibility; legacy alias resolves the default project.
- `test/integration/migrations.sh`: new table counts and `3` migrations.
- `test/integration/registry_seed.sh`: demo entries land in the `default`
  project; `prod` is protected.
- Live Postgres (existing pattern): project isolation for identical
  `(kind, name)`; concurrent saves still gap-free within a project.
- `test/integration/realworld.sh` and the Hurl suite must stay green.

## 9. Ordered checklist

1. ✅ **Migration + mirror** — `20260920000000_workspace_and_projects.sql`,
   `schema.sql`/`queries.sql` updated, `migrations.sh` counts bumped. Verified
   on `todobackend_test`: apply → rollback `--all` → reapply (15 tables, 3
   migrations), plus a data backfill (legacy user/entry/tags → default team +
   project, entry scoped, `prod` protected). New queries execute live.
2. `queries.ml`/`queries.mli`: workspace queries + entry project scoping
   (hand-written, as before; `.ocamlformat-ignore` already covers them).
3. Domain modules + `Access` + `access_test`.
4. `Workspace_port` + `Postgres_workspace_repository`.
5. Workspace service + DTO/controller + `App`/`main`/fakes wiring; workspace tests.
6. Extend `Entry_port`, `Postgres_entry_repository`, `Entry_service` with actor +
   project + authorization; registry tests.
7. Project-scoped registry routes + legacy alias; OpenAPI export; regenerate the
   TypeScript client.
8. Update `ui/`: projects context, switcher, routes, permission-aware actions;
   typecheck + build + headless-Chrome check.
9. Docs: mark the design phase 1 done, update `README`/`docs/product`, seed.

## 10. Verification

```sh
opam exec -- dune build --build-dir _build_reg @all @runtest @fmt
DATABASE_URL=postgresql://todo:todo@localhost:5439/todobackend_test \
  test/integration/migrations.sh
make seed-demo && test/integration/registry_seed.sh
make openapi            # then regenerate client/src/generated
cd ui && npm run typecheck && npm run build
```

`psql` is not on the host PATH; use `docker exec orest-db-1 psql …`, and create
`todobackend_test` in the container for the migration test.

## 11. Risks

- **Authorization regressions.** Every registry read/write path changes. The
  role matrix is unit-tested and the router suite covers the main matrix cells.
- **Legacy alias semantics.** "Default project" must be deterministic; derive it
  from membership, create personal provisioning only when a user has none.
- **Query surface.** Workspace CRUD is a large hand-written query set. Keep the
  same generated-module convention and regenerate with `sqlc` once available.
- **UI churn.** Route changes ripple through `EntriesPage`, `EntryPage`, and the
  client. Do it in step 8 after the API is frozen.

## 12. Progress

Implemented:

1. ✅ **Migration + mirror** — `20260920000000_workspace_and_projects.sql`,
   `schema.sql`/`queries.sql` updated, `migrations.sh` counts bumped. Verified
   on `todobackend_test`: apply → rollback `--all` → reapply (15 tables, 3
   migrations), plus a data backfill (legacy user/entry/tags → default team +
   project, entry scoped, `prod` protected). Applied to the dev database.
2. ✅ **Generated queries** — `queries.ml`/`queries.mli` carry the project-scoped
   registry queries and the workspace query set (`CreateTeam` …
   `DeleteProjectTag`).
3. ✅ **Domain + authorization** — `Project_id`, `Team_id`, `Project_slug`,
   `Team_slug`, `Team_role`, `Capability`, `Access`, `Entry_visibility`,
   `Entry_status`; `Entry` and `Entry_filter` are project-aware. The matrix is
   unit-tested in `test/domain_authorization_test.ml`.
4. ✅ **Workspace port + adapter** — `Workspace_port` with
   `ensure_default_project`, `project_role`, and `project_tag_protected`;
   `Postgres_workspace_repository`. New users join the shared `default` project
   (dev/demo default; make configurable before a real deployment).
5. ✅ **Entry port/adapter/service** — every registry use case takes the acting
   user, resolves the entry's project, and enforces the capability matrix,
   including protected-tag moves and private-entry visibility. `PATCH` sets
   `visibility`/`status`; archived entries reject new versions.
6. ✅ **OpenAPI + client** — regenerated `openapi.json` and
   `client/src/generated`; both the client and `ui/` typecheck and build.
7. ✅ **Seed** — `db/seed/registry_demo.sql` provisions the default project and
   tag catalogue; verified idempotent (9 entries, 14 versions, 7 tags).
8. ✅ **Workspace HTTP slice** — `lib/web/workspace/` serves `/api/me`, team and
   project CRUD, membership, and the per-project tag catalogue. Authorization
   is enforced by `Workspace_service`; `me` provisions the default project.
9. ✅ **Project-scoped registry routes** — `/api/projects/:project/entries…` is
   canonical; `/api/registry…` remains as a deprecated alias resolving the
   caller's default project. The tag catalogue owns `/projects/:project/tags`.
10. ✅ **Router tests** — `test/registry_test.ml` covers `/api/me`, team and
    project creation, project isolation (non-member `404`), private visibility,
    and protected-tag authorization (`403` for a member, `200` for a normal tag).
11. ✅ **Web UI** — `WorkspaceProvider`/`useWorkspace` + role helpers; a project
    switcher (with new project/team), project-scoped entry routes, a settings
    page (general/members/tags), and a team page (members/projects). Actions are
    gated by the same role matrix and viewers see a "View only" badge. Verified
    with headless Chrome: root redirect, switcher, settings tabs, team page, and
    entry editor render with no runtime errors.

Remaining for phase 1:

- **Live concurrency test** — two saves in one project keep gap-free versions.
- **`sqlc generate`** — replace the hand-written `queries.ml`/`queries.mli` once
  the pinned `sqlc-ocaml` checkout is available.

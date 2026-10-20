# Design: teams, projects, and collaborative entries

Status: **proposal — not implemented**. This document describes how to grow the
registry from a single shared, flat namespace into a multi-tenant workspace where
entries belong to a **project** inside a **team**, with roles, review, and an
audit trail. It follows the existing [dependency and directory
guide](dependency-and-directory-guide.md); section 14 lists the layering.

Read alongside the current [registry plan](../history/registry-plan.md), which this extends
rather than replaces.

## 1. Why

Today every entry is global:

```text
registry_entries
  id, kind, name, description, created_by, created_at, updated_at
  UNIQUE (kind, name)                 -- one flat namespace for the whole app
```

`created_by` and `author_id` are recorded but never consulted. Any authenticated
user can read and write any entry, list every tag in the system, and delete any
entry. That is fine for a personal tool and wrong for a team: names collide,
there is no boundary between work, no notion of "who may promote to prod", and no
record of who did what.

The goal is to keep the parts that work — opaque domain types, the append-only
versioning rule, free-form tags — and add the tenancy and
collaboration layer around them.

## 2. Goals and non-goals

**Goals**

- Group entries by **project**; a project is the unit people share and switch
  between.
- Group projects by **team** so members and roles are managed once.
- Enforce **roles** on every read and write, at the service layer.
- Make tags **project-scoped release channels** with protection on the
  important ones (`prod`).
- Make entries **collaborative objects**: owners, visibility, status, watchers,
  comments, and an activity feed.
- Preserve the versioning rule: *a save creates a version only when content
  changes*.
- Make the migration of existing data and the legacy flat API non-breaking.

**Non-goals (for now)**

- Granular per-field ACLs, field-level encryption, or secret storage.
- SSO/SAML/SCIM, billing, or org-wide policy engines.
- Real-time collaborative editing.
- Cross-project entry imports (a deliberate later feature).

## 3. Tenancy model

```text
User ──< team_member >── Team ──< projects >── Project ──< registry_entries
                                   │                         │
                                   ├── project_members       ├── registry_entry_versions
                                   ├── project_tags          ├── registry_entry_tags
                                   └── project_tokens        ├── registry_entry_owners
                                                             ├── registry_entry_comments
                                                             └── registry_entry_stars / _watchers
                                                                 registry_activity (project + entry)
```

- **Team** — the membership boundary. Has members and roles. Owns projects.
  A user's auto-provisioned `personal` team makes the single-user flow
  zero-friction.
- **Project** — the sharing and switching unit. Owns entries, release tags,
  environment settings, and tokens. Has a globally unique `slug` so routes stay
  short (`/api/projects/:project/...`).
- **Membership** — a user's role in a team; optionally overridden on one
  project (for external collaborators or restricted projects).

Project slugs are globally unique and lowercase (`support-bot`, `checkout`).
Team slugs are globally unique as well. Entries are addressed by **numeric id**
in URLs. The `(project_id, kind, name)` unique key still makes `config/gateway`
in `checkout` and `config/gateway` in `support-bot` distinct entries, and names
remain for display, search, and uniqueness enforcement.

### 3.1 Roles and capabilities

One role lattice is reused for team and project membership:

```text
viewer  <  member  <  admin  <  owner
```

| Capability | viewer | member | admin | owner |
|---|:--:|:--:|:--:|:--:|
| View project, entries, versions, activity | ✓ | ✓ | ✓ | ✓ |
| View `private` entries | | owner/creator | ✓ | ✓ |
| Create entries | | ✓ | ✓ | ✓ |
| Edit entries, save versions | | ✓ | ✓ | ✓ |
| Delete entries | | | ✓ | ✓ |
| Move a normal tag / channel | | ✓ | ✓ | ✓ |
| Move a **protected** tag (`prod`) | | | ✓ | ✓ |
| Manage the tag catalogue | | | ✓ | ✓ |
| Manage project members | | | ✓ | ✓ |
| Manage project settings, archive/delete project | | | | ✓ |
| Manage team members | | | | ✓ |
| Manage project tokens | | | | ✓ |

- A user's **effective role** on a project is `max(team role, project role)`;
  a project row can only widen, never narrow, a team role.
- `private` entries are visible to their owner(s), their creator, and project
  admins/owners.
- Missing read access returns `404` (do not leak existence); an authenticated
  user with insufficient role on a visible resource gets `403`.

## 4. Entry model changes

```ocaml
(* lib/domain/entry.ml *)
type t = {
  id : Entry_id.t;
  project_id : Project_id.t;          (* NEW *)
  kind : Entry_kind.t;
  name : Entry_name.t;
  description : string option;
  visibility : Visibility.t;          (* NEW: Project | Private *)
  status : Status.t;                  (* NEW: Active | Archived *)
  created_by : User_id.t;
  created_at : Ptime.t;
  updated_at : Ptime.t;
  archived_at : Ptime.t option;       (* NEW *)
}
```

- `UNIQUE (kind, name)` becomes `UNIQUE (project_id, kind, name)`.
- `status = archived` is a soft delete: the entry stays readable and
  resolvable, disappears from default listings, and cannot accept new versions
  until unarchived. Hard delete remains an admin action.
- `visibility` is the only ACL on an entry. Per-user grants are intentionally
  avoided; owners plus role cover the real cases.
- **Owners** (`registry_entry_owners`) are the people accountable for an entry.
  Owners are notified on changes and are the natural reviewers. An entry with no
  explicit owner falls back to its creator.
- `Entry_filter` gains `project_id` (required), plus `owner`, `status`,
  `starred_by`, and `env` (a tag name) filters.

Version rows are unchanged except for one additive column:

```ocaml
(* lib/domain/entry_version.ml — additive *)
type t = {
  (* …existing fields… *)
  metadata : (string * string) list;  (* NEW: source=ui|api|cli, request_id, … *)
}
```

The save/diff/`base_version` rule is untouched, including `409` on a stale base.

## 5. Tags become project-scoped channels

The existing free-form tag that *points at a version* is exactly the release
channel model (`prod` → version 3). The change is to scope it and let a project
govern it, without giving up free-form creation.

New optional catalogue:

```sql
CREATE TABLE project_tags (
  project_id  BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name        TEXT NOT NULL,                    -- normalized, free-form
  display_name TEXT,
  color       TEXT,
  protected   BOOLEAN NOT NULL DEFAULT FALSE,   -- e.g. prod
  position    INTEGER NOT NULL DEFAULT 0,
  created_by  BIGINT REFERENCES app_users(id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (project_id, name)
);
```

- Assigning a brand-new tag to an entry **implicitly creates** its catalogue row
  (free-form is preserved), exactly as tags are created today.
- The catalogue adds presentation (color), ordering, and the `protected` flag.
- `registry_entry_tags` is unchanged; it is already keyed by `(entry_id, tag)`
  and inherits the project through the entry.
- Listing/deleting tags becomes project-scoped:
  `GET /api/projects/:project/tags`, `DELETE /api/projects/:project/tags/:tag`.
- Moving a protected tag requires `admin`+ and, when the project setting
  `require_approval_for_protected` is on, an approved change request (section 7).

Why not introduce a separate `environment` concept? Two reasons. The tag pointer
already models promotion and rollback, and adding a parallel concept would split
resolution and history. If environments later need ordered promotion rules or
per-environment retention, the catalogue is the natural place to grow that
(`project_tags.kind = 'channel'`) without a breaking migration.

## 6. Collaboration on an entry

| Feature | Table | Notes |
|---|---|---|
| Owners | `registry_entry_owners (entry_id, user_id, created_at)` | accountable reviewers |
| Stars | `registry_entry_stars (entry_id, user_id, created_at)` | personal favourites, powers "Starred" filter |
| Watching | `registry_entry_watchers (entry_id, user_id, created_at)` | change notifications (delivery is later) |
| Comments | `registry_entry_comments (id, entry_id, version_number?, parent_id?, author_id, body, created_at, edited_at, resolved_at, resolved_by)` | one level of replies; can anchor to a version |
| Activity | `registry_activity (id, project_id, entry_id?, actor_id, verb, summary, metadata JSONB, created_at)` | append-only audit + feed |

Activity verbs: `entry.created`, `entry.updated`, `entry.archived`,
`version.saved`, `tag.assigned`, `tag.unassigned`, `comment.created`,
`member.added`, `member.removed`, `change.approved`, `change.merged`. The service
writes the event in the same transaction as the mutation, so the log cannot
diverge from state.

Comments and activity are read by `viewer`+, written by `member`+.

## 7. Review and approval (protected promotion)

Optional, phased last, but designed now so the schema does not churn:

```sql
CREATE TABLE registry_change_requests (
  id BIGSERIAL PRIMARY KEY,
  entry_id BIGINT NOT NULL REFERENCES registry_entries(id) ON DELETE CASCADE,
  author_id BIGINT NOT NULL REFERENCES app_users(id),
  base_version INTEGER NOT NULL,
  title TEXT NOT NULL,
  body TEXT,
  content TEXT NOT NULL,
  format TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'open'
    CHECK (status IN ('open','approved','rejected','merged','withdrawn')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  decided_at TIMESTAMPTZ,
  decided_by BIGINT REFERENCES app_users(id),
  merged_version INTEGER
);

CREATE TABLE registry_change_request_reviews (
  request_id BIGINT NOT NULL REFERENCES registry_change_requests(id) ON DELETE CASCADE,
  reviewer_id BIGINT NOT NULL REFERENCES app_users(id),
  decision TEXT NOT NULL CHECK (decision IN ('approve','request_changes','reject')),
  comment TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (request_id, reviewer_id)
);
```

Flow: a `member` proposes a change against a `base_version`; reviewers approve;
an `admin`+ merges, which applies the existing save rule and then moves the
protected tag. A request whose `base_version` is no longer newest becomes
stale and must be rebased. Approval and merge can be restricted to owners.

## 8. Data model (migration sketch)

New migration `db/migrations/<timestamp>_workspace_and_projects.sql`, mirrored
into `db/schema.sql` and `db/queries.sql`.

```sql
CREATE TABLE teams (
  id BIGSERIAL PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  is_personal BOOLEAN NOT NULL DEFAULT FALSE,
  created_by BIGINT NOT NULL REFERENCES app_users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE team_members (
  team_id BIGINT NOT NULL REFERENCES teams(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('owner','admin','member','viewer')),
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
  created_by BIGINT NOT NULL REFERENCES app_users(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  archived_at TIMESTAMPTZ
);

CREATE TABLE project_members (
  project_id BIGINT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id BIGINT NOT NULL REFERENCES app_users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('owner','admin','member','viewer')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (project_id, user_id)
);

-- registry_entries: add project scope and collaboration columns (backfilled)
ALTER TABLE registry_entries
  ADD COLUMN project_id BIGINT REFERENCES projects(id) ON DELETE CASCADE,
  ADD COLUMN visibility TEXT NOT NULL DEFAULT 'project',
  ADD COLUMN status TEXT NOT NULL DEFAULT 'active',
  ADD COLUMN archived_at TIMESTAMPTZ;
-- …backfill project_id, then SET NOT NULL and swap the unique constraint…
```

Indexes to add: `registry_entries (project_id, kind, name)`,
`registry_entries (project_id, updated_at DESC)`,
`registry_entry_versions (entry_id, version_number DESC)` (exists),
`registry_activity (project_id, id DESC)` and `(entry_id, id DESC)`,
`registry_entry_comments (entry_id, id)`.

`ON DELETE CASCADE` from project keeps deletion honest; `app_users` deletion
cascades membership and content by authorship, matching the current design.

## 9. HTTP API

Everything is project-scoped. Manager-facing routes live under
`/api/teams/:team`, entry routes under `/api/projects/:project`.

```text
# Identity
GET    /api/me                                  user + memberships + projects

# Teams
GET    /api/teams
POST   /api/teams                               { slug, name }
GET    /api/teams/:team
PATCH  /api/teams/:team
DELETE /api/teams/:team
GET    /api/teams/:team/members
POST   /api/teams/:team/members                 { user, role }
PATCH  /api/teams/:team/members/:user
DELETE /api/teams/:team/members/:user

# Projects
GET    /api/teams/:team/projects
POST   /api/teams/:team/projects                { slug, name, description }
GET    /api/projects/:project
PATCH  /api/projects/:project
DELETE /api/projects/:project
GET    /api/projects/:project/members
POST   /api/projects/:project/members
PATCH  /api/projects/:project/members/:user
DELETE /api/projects/:project/members/:user
GET    /api/projects/:project/tags              tag catalogue (with protection)
POST   /api/projects/:project/tags
PATCH  /api/projects/:project/tags/:tag
DELETE /api/projects/:project/tags/:tag

# Entries  (:id is the numeric entry id)
GET    /api/projects/:project/entries           ?kind=&tag=&env=&owner=&status=&starred=&q=&limit=&offset=
POST   /api/projects/:project/entries
GET    /api/projects/:project/entries/:id
PATCH  /api/projects/:project/entries/:id       { description, visibility, status }
DELETE /api/projects/:project/entries/:id
GET    /api/projects/:project/entries/:id/versions
POST   /api/projects/:project/entries/:id/versions
GET    /api/projects/:project/entries/:id/versions/:number
GET    /api/projects/:project/entries/:id/resolve   ?env=prod
PUT    /api/projects/:project/entries/:id/tags/:tag { version }
DELETE /api/projects/:project/entries/:id/tags/:tag
PUT    /api/projects/:project/entries/:id/star
DELETE /api/projects/:project/entries/:id/star
PUT    /api/projects/:project/entries/:id/watch
DELETE /api/projects/:project/entries/:id/watch
GET    /api/projects/:project/entries/:id/owners
PUT    /api/projects/:project/entries/:id/owners/:user
DELETE /api/projects/:project/entries/:id/owners/:user
GET    /api/projects/:project/entries/:id/comments
POST   /api/projects/:project/entries/:id/comments
PATCH  /api/projects/:project/comments/:comment
DELETE /api/projects/:project/comments/:comment
GET    /api/projects/:project/entries/:id/activity
GET    /api/projects/:project/activity

# Change requests (phase 4)
GET    /api/projects/:project/entries/:id/changes
POST   /api/projects/:project/entries/:id/changes
GET    /api/projects/:project/changes/:change
POST   /api/projects/:project/changes/:change/reviews
POST   /api/projects/:project/changes/:change/merge
```

`resolve` keeps the `?tag=` spelling as an alias for `?env=`. New error codes:
`403 forbidden` (insufficient role), `410 gone` (resolving an archived entry is
still `200`; `410` is reserved for a deleted project token). Validation reuses
the DTO rules from the current plan; tag and slug validation are shared helpers.

### 9.1 Compatibility with the former flat API

The flat `/api/registry/entries…` alias was removed once `ui/` moved to the
project-scoped routes; the generated TypeScript client, the `ui/` app, and the
demo seed all use `/api/projects/:project/entries…` now. The shared `default`
project remains: new sign-ups join it through `ensure_default_project`, so the
demo data stays visible to every user, and the seed provisions it on a fresh
database.

The account slice is untouched: same routes, same bearer scheme, same
`UNIQUE (username)`/`email` rules. Teams/projects touch only `app_users.id`.

## 10. Authorization enforcement

Authorization is not middleware; it is a domain rule, so it lives in the
service layer where the resource and the actor are both known.

- A new `workspace` slice owns teams, members, projects, and role resolution.
- Its `Workspace_port` exposes `role_for_project : User_id.t -> Project_id.t ->
  Team_role.t option` and `role_for_team`.
- `Entry_service` methods gain an `~actor:User_id.t` (and `~project`) argument and
  call a shared `Access.require : role -> Capability.t -> unit App_effect.t`.
- The controller only authenticates the user and passes the id down, as it does
  for `create` and `save` today.
- Failures map to `App_error.Forbidden` / `Not_found` in the existing structured
  error model. `Forbidden` is a new variant alongside `Conflict`/`Not_found`.

The capability set from section 3.1 is a small enum; the matrix is a pure
function `role -> Capability.t -> bool`, unit-tested in isolation.

## 11. Migration and seeding

1. Create the workspace tables.
2. Create a shared `default` team and `default` project.
3. Add every existing `app_users` row to the default team as `admin` and to the
   default project as `admin` — preserving today's shared-visibility behaviour.
4. Backfill `registry_entries.project_id` to the default project; make it
   `NOT NULL`; swap the unique constraint.
5. Seed the tag catalogue from existing tags, marking `prod` and `production`
   protected.
6. Record a backfill activity event per entry so the feed is not empty.

New sign-ups are provisioned lazily by the registry service: the first registry
request from a user with no membership creates a personal team and a `main`
project, then optionally joins the shared default project in non-production.
`scripts/seed_demo.sh` adds the demo owner to the default project explicitly, so
demo data stays visible to whoever the seed targets.

Rollback drops the new tables and the added columns/constraints. The initial and
registry migrations stay immutable; this is a new forward migration.

## 12. UI changes

- **Project switcher** in the top bar (recent + starred projects, "New project",
  "New team").
- Routes: `/projects/:project/entries`, `/projects/:project/entries/:name`,
  `/teams/:team`, `/projects/:project/settings/{general,members,tags,tokens}`.
- **Entries list**: filter bar (kind, tag/channel, owner, status, starred, text),
  owner and last-change columns, and a permission-aware "New entry" button.
- **Entry page** tabs: Content (existing editor), Versions, Channels, Comments,
  Activity, Settings (visibility, status, owners). A "View only" badge appears
  for viewers; disabled actions explain the required role.
- **Collaboration**: comment box with version anchoring, an activity timeline,
  watch/star toggles, and (phase 4) a change-request diff view.
- The design system gains `Avatar`, `AvatarGroup`, `Tabs`, `Timeline`,
  `RoleBadge`, and `Combobox`/`CommandMenu` primitives for the switcher.

## 13. Testing

- **Role matrix** as a pure unit test in `lib/web/workspace` or a small
  `access_test.ml`.
- **Registry authorization** through the application handler: a viewer cannot save; a
  member cannot move a protected tag; an admin can; a user of project A gets
  `404` for project B's entry; a private entry is hidden from a plain member.
- **Project isolation** in the adapter, with live Postgres: two projects, the
  same `(kind, name)`, no cross-talk in list/resolve.
- **Activity emission**: every mutation in the service test writes exactly one
  event with the right verb and actor; the transaction boundary means a failed
  save writes none.
- **Migration**: `test/integration/migrations.sh` grows apply/rollback/reapply
  counts; a new assertion checks the default project backfill and the swapped
  unique constraint.
- **Seed**: `test/integration/registry_seed.sh` asserts the demo entries land in
  the default project and the `prod` tag is protected.
- **Compatibility**: the registry tests assert the project-scoped registry
  routes and project isolation (the flat alias has been removed).

## 14. Code layout (feature slices)

```text
lib/domain/            team_id, team_slug, team, team_role, team_member,
                       project_id, project_slug, project, project_member,
                       capability, role, visibility, status, entry_comment,
                       activity_event, change_request
lib/ports/             workspace_port.mli       (teams, members, projects, roles)
                       entry_port.mli           (extended: project scope, owners,
                                                 stars, watchers, comments,
                                                 activity, change requests)
lib/application/       workspace_service.ml
                       access.ml / access.mli    (role x capability matrix)
                       entry_service.ml          (extended: ~actor, ~project)
lib/infrastructure/    postgres_workspace_repository.ml
                       postgres_entry_repository.ml (extended)
lib/api/               workspace_dto.ml, workspace_api.ml, registry_dto.ml, registry_api.ml
lib/web/workspace/     workspace_controller.ml
lib/web/registry/      registry_controller.ml (new routes + alias)
db/migrations/         <ts>_workspace_and_projects.sql
```

Composition edits: `lib/app/app.{ml,mli}` gain a `workspace` port and the new
endpoints; `bin/main.ml` builds the workspace adapter, and the test harness builds the same
adapter on its test database. No existing slice changes except composition.

## 15. Delivery phases

1. **Tenancy** — teams, projects, membership, roles; `project_id` on entries;
   authorization in the service; `Access` matrix; project switcher; legacy alias.
2. **Collaborative entries** — visibility, status/archival, owners, stars,
   watching, comments, activity feed; entry page tabs.
3. **Governed channels** — tag catalogue with protection; protected promotion
   rule; project settings; project API tokens for read-only consumers.
4. **Review workflow** — change requests, approvals, merge-with-promotion, diff
   view, notifications/webhooks.

Each phase is independently shippable and keeps the versioning rule and the
bearer authentication intact.

## 16. Open questions

1. **Team and project, or project only?** The design assumes a team owns many
   projects. If teams are not needed yet, a project with direct members is a
   smaller first step and the team layer can be added later without changing the
   entry model. Recommend keeping teams; it is where membership is managed once.
2. **Shared default project.** Auto-joining every user to a shared `default`
   project preserves the current shared demo. In a real deployment that is
   surprising; it should be a dev/demo setting. Confirm.
3. **Channels vs environments.** Recommending protected tags over a separate
   environment entity (section 5). Confirm, since it fixes the `resolve` model.
4. **Entry moves.** Should an entry be movable between projects? Default is no
   (create in the target project instead); a copy/import feature can follow.
5. **Delete policy.** Hard delete restricted to `admin`+; editors can archive.
   Confirm, especially whether editors may hard-delete `private` entries they
   own.
6. **Approval default.** `require_approval_for_protected` defaults to off; teams
   opt in. Confirm.
7. **Slug uniqueness.** Project and team slugs globally unique (shorter routes)
   versus unique per team (more freedom). Recommend global.
8. **Retention.** Keep all versions forever (current behaviour) or let a project
   set a retention policy.
9. **Consumer auth.** Read-only project tokens in phase 3, or keep user JWTs
   only for now.

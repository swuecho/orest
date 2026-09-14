# UI redesign plan grounded in the backend

Status: proposed implementation plan. Surveyed 2026-09-14.

## Decision

Use **Team → Project → Entry → Version** as the product vocabulary. Team matches the existing `teams` entity, `team_id` relationships, and API terminology. Do not introduce a Workspace label or another database level. Account and personal API keys remain outside teams.

A user can access a project directly without membership in its team. Provide a separate **Shared with me** destination; never require team membership to open an authorized project.

This survey inspected checked-in schema, migrations, SQL queries, repositories, application services, HTTP controllers, DTOs, and existing frontend navigation. It did not inspect the running database or prove that deployed migrations match the repository. Older product proposals are not treated as implementation evidence.

## Findings and UI consequences

| Implemented model | UI consequence | Evidence |
| --- | --- | --- |
| Teams own projects; team and project memberships are separate | Keep Team terminology and retain direct project access | `db/schema.sql`, `db/queries.sql` |
| Effective project role is the higher of team and direct roles | Show inherited role, direct role, and effective access separately; reducing direct access cannot override inherited access | `lib/infrastructure/postgres_workspace_repository.ml`, `project_role` |
| Project slugs are globally unique, while entry names are unique within project + kind | Generate an editable project identifier with collision feedback; retain kind next to entry identity since names may repeat across kinds | `db/schema.sql` |
| Entry kinds are config, template, prompt | Use one Entries library with kind filters, not three independent navigation branches | `db/schema.sql` |
| Version content, hash, format, author and message are stored separately from entry metadata | Separate document editing/history from description, visibility and ownership | `db/schema.sql`, `lib/application/entry_service.ml` |
| Tag assignments point to a specific version; project tag definitions include protection, display name, color and order | Present “Version channels (tags)” such as prod → v3; moving a channel is distinct from saving content | same sources; `lib/application/workspace_service.ml` |
| Private reads allow the creator and project admins/owners | Label private visibility “Creator and project admins”; entry owners are not a sharing ACL | `lib/application/entry_service.ml`, `can_view` |
| Stars, watchers, owners, comments and activity are stored | Use Star, Follow, Owners, Discussion and Activity in entry detail; do not promise email notifications from watcher storage alone | schema and entry service |
| Entry archiving blocks content saves; entry deletion is a separate operation | Archived banner, restore affordance, and explicit permanent-delete action | entry service and SQL |
| API keys belong to users and have expiry/revocation, with no team/project scope columns | Keep Personal API keys in account navigation; do not offer project-scoped keys in the UI | schema, `lib/application/api_key_service.ml` |
| Project activity HTTP endpoint already exists | Add Activity after visibility behavior is verified | `lib/web/registry/registry_controller.ml` |
| Project archived_at and settings JSON exist in storage, but reviewed team update routes expose name and description only | Do not add functioning archive-project or arbitrary settings controls merely because columns exist | schema, team controller and DTO |
| /me may auto-enroll a user with no projects into shared `default` as member; otherwise provisions Personal/Main | Production onboarding must replace/configure demo enrollment before presenting private team guarantees | repository `ensure_default_project`, team service `me` |

## Navigation and page structure

Use a persistent desktop sidebar and a mobile navigation drawer with the same labels and selected state. Keep account navigation available throughout.

Implemented as a two-level topbar scope switcher plus a **contextual** sidebar: the
sidebar renders exactly one level (registry directory, team, or project) so team
and project navigation are never shown at the same time. A project links back up
to its owning team (or *Shared with me*) via an explicit parent link.

```text
Registry
[Team ▾ Acme] ▸ [Project ▾ Customer Support]        [account menu]

SIDEBAR (team scope)          SIDEBAR (project scope)
TEAM                          PROJECT
Acme                          Customer Support
  Projects                      Entries
  Members                       Project settings
  Team settings                TEAM  Acme →
All teams / Shared with me

SIDEBAR (directory scope)
REGISTRY
All teams
Shared with me
```

The `Team ▸ Project` switcher in the topbar makes the parent/child relationship
explicit and keeps scope switching available on every page. Entries are the
everyday surface, so a project is the primary context: while a project is open
the team selector reads as a quiet parent crumb, the project sidebar shows only
`Entries` and `Project settings`, and `/` opens the first project's entries when
there is no saved location. Team management (Projects/Members/Team settings) is
reached deliberately and its links are kept out of the project sidebar.
Show the project selector only while a project is open; team management pages
and *Shared with me* are not project-scoped and must not imply a selected
project. Team pages remain reachable while inside a project through the sidebar
parent link. On a direct-access project with no team membership, show “Shared
with me” as context and omit inaccessible team management links. Do not invent a
team name when /me only returns a team ID.

The team selector changes scope. The project selector lists projects in that team. Place project creation on the Projects page and team creation as a distinct selector action that opens a dedicated form. Do not put nested creation workflows into the switcher menu.

Breadcrumbs describe location: `Acme / Customer Support / Entries / support-reply`. Ancestors are links where authorized; current page uses aria-current. Explicit Team and Project selector labels resolve duplicate names such as Default/Default. Slugs remain secondary metadata.

Persist the last valid project/location locally, scoped by signed-in user. Treat this only as a navigation preference: revalidate against /me on return, fall back to an accessible team or Shared with me, and clear invalid selections. Brand and “Back to registry” restore useful context rather than selecting the alphabetically first project.

## Proposed frontend routes

These are browser routes, not API renames. Keep current numeric identifiers and redirect existing links.

| Page | Browser route |
| --- | --- |
| Team projects | `/teams/:team/projects` |
| Team members | `/teams/:team/members` |
| Team settings | `/teams/:team/settings` |
| Direct-access projects | `/shared-projects` |
| Project library | `/projects/:project/entries` |
| Project activity | `/projects/:project/activity` |
| Project general settings | `/projects/:project/settings/general` |
| Project access | `/projects/:project/settings/access` |
| Project channel definitions | `/projects/:project/settings/channels` |
| Entry content | `/projects/:project/entries/:id` |
| Entry history | `/projects/:project/entries/:id/versions` |
| Entry discussion | `/projects/:project/entries/:id/discussion` |
| Entry activity | `/projects/:project/entries/:id/activity` |
| Personal API keys | `/account/api-keys` |

Use URLs for section selection and existing query parameters for list filters/pagination. Redirect `/teams/:team` to team Projects and `/projects/:project/settings` to General. Back, refresh and direct links must preserve section context.

## Page plans

### Team Projects

Title includes team name, with Projects as the section. List project name, description when available, and effective role. Use a clear New project primary action for admins/owners. Avoid unsupported aggregate entry counts or last-edited metrics. Empty states distinguish no projects, no permission to create, and load failure.

Creation asks for Name first and derives an editable slug. Make owning team explicit and handle globally unique slug conflicts without discarding input. A newly created team must become the target of its subsequent project creation; the current switcher can retain the previously active team when moving between its create modes.

### Team Members and project Access

Use Members consistently rather than switching between People and Members. Label the stored member role as Editor in the UI, with the API value unchanged.

Team Members manages inherited membership. Project Access separates direct membership from inherited team access and explains the effective role. A removal confirmation must state when inherited access remains. Do not call existing-user membership addition an email invitation: no invitation table or delivery workflow was found in this survey.

The current /me project payload provides effective role only. Full provenance requires joining authorized membership data or, preferably, a backend access-summary response. Direct-project users must not gain access to team member lists through this redesign.

### Project settings

Use General, Access, and Version channels as linkable sections. General includes existing name/description updates and a separated destructive section. Do not add unsupported settings merely to populate the screen. Team deletion and project deletion cascade through child records; describe concrete scope and avoid calling permanent deletion “archive.”

Channel definitions show name, display label, protection and ordering. On entry detail, show assignments as `prod → v3` with a protected indicator. Explain that moving the pointer affects which content consumers resolve; creating a version does not automatically move an existing channel.

### Entry library and detail

Keep all kinds in one library. Names, kind, description, status and updated time form the scanning hierarchy. Keep filters shareable and resettable. Preserve kind as a discriminator for same-name entries.

Entry detail uses Content, Versions, Discussion, and Activity. Content is the default; secondary metadata includes visibility and owners. Star is personal bookmarking; Follow is subscription state with no unsupported delivery promise. History shows version number, author, date, message and format. Save handles unchanged content and stale-base conflicts distinctly; preserve user edits on conflict and offer reload/reconciliation rather than silently overwriting.

Do not add whole-team search, global starred entries, review approvals, or compare features as if APIs already support them. Those require separate contracts or explicitly client-side implementations.

## Backend dependencies and correctness gates

1. **Production provisioning:** configure demo enrollment separately; production must not silently join shared default. Define whether every new user receives Personal/Main or chooses team creation. /me exposes no isPersonal field today, even though team detail does; extend bootstrap metadata before showing personal badges in the selector.
2. **Permission consistency:** the domain capability matrix reserves Manage_project/Manage_team for owners, while team services permit several management actions to admins. Use operation-specific enforced behavior for the first UI and reconcile the backend definitions; a generic “can manage” assumption is insufficient. Test assignment of privileged roles and last-owner behavior before exposing richer access editing.
3. **Private entry behavior:** read paths enforce creator/admin visibility, but several mutation paths authorize project role without consulting can_view. Project-wide activity is also returned without the entry-level visibility check in the service. Audit and test these before presenting private as a complete confidentiality boundary or adding a project activity feed.
4. **Pagination:** entry visibility is filtered in the service after the repository list call. This can produce short pages and incorrect has-next inference. Move access filtering before limit/offset or supply a reliable authorized pagination contract.
5. **Access provenance:** expose inherited role, direct role and effective role with appropriate visibility. Current user-directory data includes collaborators and is not an authoritative membership roster.
6. **Deletion and archiving:** keep existing destructive semantics explicit. A reversible project archive experience needs backend endpoints and lifecycle behavior, not only UI controls.

These are findings from code review, not executed exploit or integration tests. Prioritize their verification alongside affected UI work.

## Delivery sequence

### Phase 1 — Establish location and scope

Use Team consistently across labels and help text. Implement a persistent sidebar, separate selectors, Shared with me, complete breadcrumbs, linkable team/settings routes and legacy redirects. Preserve existing backend names. Fix newly created team selection and last-location return behavior. Deliver navigation first without adding unsupported product features.

Acceptance: team member and project-only member can reach all authorized projects; no inaccessible team links; duplicate names are understandable; refreshing/back navigation retains sections; mobile drawer supports keyboard focus, Escape and focus return.

### Phase 2 — Organize project work

Restructure Project settings into General/Access/Channels; improve Projects page and creation; add entry detail routes and distinguish save/version/channel actions. Resolve access provenance before displaying an authoritative effective-access breakdown. Address private visibility and pagination gates before relying on them in the new experience.

Acceptance: inherited access cannot be portrayed as revoked by removing direct membership; protected-channel controls match enforced permissions; stale edits are preserved; archived entries are visibly read-only; same-name/different-kind entries remain distinguishable.

### Phase 3 — Production onboarding and collaboration

Replace demo provisioning for production, surface personal team metadata, then introduce project Activity after private-event filtering is verified. Refine discussion, owners and follow states; keep account API keys outside team scope.

Acceptance: new production accounts do not receive shared-demo access; activity respects entry visibility; keys remain clearly account-wide; empty, denied, loading and error states have useful recovery paths.

## Validation and scope

Use existing backend and frontend checks plus targeted role/access integration tests for behavioral changes. Manually verify owner, admin, editor, viewer, direct-project-only access, multiple teams, duplicate names, empty team and revoked membership. Review desktop and narrow mobile layouts, keyboard navigation, focus restoration, browser Back, deep links and legacy redirects.

This deliverable changes the plan only. It does not rename database tables, migrate data, change permissions, or implement the new navigation.

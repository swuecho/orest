# Registry web UI

A Vite + React + TypeScript app for the config/template/prompt registry. It
consumes the generated client in [`client/src/generated`](../client/src/generated)
and talks to the API over the same endpoints the server publishes.

## Features

- **Auth** — register, sign in, and log out. The JWT is kept in `localStorage`
  under `orest.token`; the app restores the session with `GET /api/user` on
  load and clears it when the token is rejected. Protected routes redirect to
  `/login`. The client sends `Bearer <jwt>` (standard HTTP bearer, wrapped by
  the generated client). A generated-client response interceptor clears the
  token and drops the session whenever an authenticated request is rejected
  with `401`, so a token that expires mid-session redirects to `/login` instead
  of leaving a broken page.
- **Entry management** — list and filter entries by kind, tag, and status, plus
  name search, with pagination; filters live in the URL so a view can be shared
  or bookmarked. Create entries, edit content and save new versions (with an
  optional change note and optimistic `baseVersion`), browse version history,
  edit the description, visibility, and status, delete entries, and
  assign/resolve/remove free-form tags (protected tags need an admin).
- **Projects and teams** — sign-in lands on a Home workspace picker (`/`) where
  the user chooses a team and then a project; the choice is saved in
  `localStorage` per user and revalidated against `/me`, with a “Continue where
  you left off” shortcut. Switching scope is a deliberate trip back to Home via
  the topbar `Team ▸ Project` button or the sidebar Home item — there are no
  inline selectors in the app chrome. A contextual sidebar shows only the level
  you are on (registry directory, team, or project), and inside a project it
  stays focused on entries. Team pages cover projects, members, and settings;
  a project opens its entries and settings, with a link back up to its owning
  team (or *Shared with me* for direct access). Routes are team- and
  project-scoped (`/teams/:team/members`, `/projects/:project/entries`,
  `/projects/:project/settings/general`), section selection lives in the URL,
  and the last valid location is restored per tab. Actions are gated by the role
  matrix (owner / admin / editor / viewer); viewers see a "View only" badge and
  read-only controls. The workspace is loaded once from `GET /api/me` and shared
  through `WorkspaceProvider`.
- **Collaboration** — star and watch toggles, entry owners and watchers, a
  threaded discussion panel (reply to any comment, edit, resolve, delete, with a
  cascade warning when deleting a comment that has replies), and an activity
  timeline, with a **Starred only** filter on the entries list. Authors, owners,
  watchers, and members render as names (with avatars) resolved through a
  project/team user directory, falling back to `#id`.
- **Format-aware editor** — a CodeMirror 6 editor themed with the design system:
  JSON and YAML are syntax-highlighted and validated inline, JSON can be
  reformatted, Markdown is highlighted, and template content highlights
  `{{placeholder}}` / `{placeholder}` variables with a sample-data preview.
  Versions and resolved tags render JSON as a collapsible tree or source. The
  editor is code-split so it only loads on pages that use it.
- **Feedback and safeguards** — action outcomes surface as toast notifications
  (`useToast`), while page-load and form-validation errors stay inline. Free-text
  filters are debounced, and unsaved entry edits are guarded by a confirmation
  dialog (plus the browser prompt on refresh or close).

## Design system

All styling comes from a reusable, dependency-free design system in
[`src/design-system/`](src/design-system/README.md): tokens (color, space, type,
elevation, motion) plus layout, control, surface, and feedback primitives
(`Button`, `Card`, `TextField`, `Badge`, `Alert`, `Table`, `ConfirmDialog`, …).
Light and dark themes are derived from the same tokens. Application-specific
layout lives in [`src/app.css`](src/app.css); feature components that carry a
dependency (the CodeMirror editor and JSON tree) or app logic (the entry editor,
kind badge, icons) live in `src/components/`. See the design-system README for
the component and token reference.

## Prerequisites

- Node.js 24 (`nvm use 24`).
- The generated API client. Run `make dev-ui` from the repository root to
generate it, watch it, and start Vite in one command, or run `npm run generate`
once in [`client/`](../client) for a manual setup.
- A running API on `http://localhost:8080` (for example `make dev`).

## Data layer

Requests go through the contract-generated TanStack Query hooks and Zod schemas
rather than hand-written `useEffect` plumbing. The conventions (generated
`*Options`, typed errors, the shared `QueryClient`, and the `@api/query` /
`@api/zod` aliases) are documented in
[Frontend data layer](../docs/product/frontend-data-layer.md).

## Run

```sh
cd ui
npm install
npm run dev      # http://localhost:5173
```

Vite proxies `/api` and `/health` to `http://localhost:8080`, so the browser
talks to one origin and no CORS configuration is required.

## Scripts

```sh
npm run dev        # development server
npm run typecheck  # tsc --noEmit
npm run build      # typecheck + production bundle in dist/
npm run preview    # serve the production bundle
```

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `VITE_API_BASE_URL` | `''` | API base URL for deployed builds. Empty means same-origin (the dev proxy). |

## Notes

- The generated client exposes the `client` singleton in `client.gen.ts`, which
  is not re-exported from the generated `index.ts`. The app imports it through
  the `@api/client` alias; SDK functions and types come from `@api`.
- Closed vocabularies (entry kinds and formats, statuses, visibilities, roles)
  come from the API contract: [`src/api/vocab.ts`](src/api/vocab.ts) derives the
  types from the generated client and exposes the `<select>` option arrays, so
  filters and comparisons cannot drift from the backend `enum`s. A backend enum
  change therefore fails `tsc` here rather than at runtime.
- `int64` identifiers are represented as JavaScript numbers (see
  [the client docs](../docs/product/typescript-client.md)).

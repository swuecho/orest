# Registry web UI

A Vite + React + TypeScript app for the config/template/prompt registry. It
consumes the generated client in [`client/src/generated`](../client/src/generated)
and talks to the API over the same endpoints the server publishes.

## Features

- **Auth** — register, sign in, and log out. The JWT is kept in `localStorage`
  under `orest.token`; the app restores the session with `GET /api/user` on
  load and clears it when the token is rejected. Protected routes redirect to
  `/login`. The generated client sends the complete `Authorization: Token <jwt>`
  value, because the server does not use a standard bearer scheme.
- **Entry management** — list and filter entries by kind and tag, create
  entries, edit content and save new versions (with an optional change note and
  optimistic `baseVersion`), browse version history, edit the description,
  delete entries, and assign/resolve/remove free-form tags.

## Prerequisites

- Node.js 24 (`nvm use 24`).
- The generated API client: run `npm run generate` once in [`client/`](../client).
- A running API on `http://localhost:8080` (for example `make dev`).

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
- `int64` identifiers are represented as JavaScript numbers (see
  [the client docs](../docs/product/typescript-client.md)).

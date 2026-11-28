# Consuming the registry API

How another service authenticates and reads a config, template, or prompt from
the registry over HTTP.

The registry is a versioned key/value store scoped to a **project**. Entries
have a `kind` (`config`, `template`, or `prompt`) and a `name`; content lives in
immutable **versions**, and **tags** (`prod`, `staging`, …) point at a version.
Consumers read content by *resolving* an entry — either the newest version or the
version a tag currently points to.

The API speaks JSON over HTTP and uses bearer auth: either a machine **API key** or
a login **JWT**. Keys are account-scoped and inherit their owner's roles.

- Local API: `http://localhost:8080`
- Through the UI dev server, `/api` is proxied to the same target.
- Full machine-readable contract: [`openapi.json`](../../openapi.json)

---

## 1. Authenticate

Every registry route requires a bearer token in the `Authorization` header. There
are two kinds, and they are interchangeable on the wire:

- **API keys** — long-lived, revocable machine credentials, minted as
  `osk_<random>` from the account menu (*API keys*, `/account/api-keys`).
  **Recommended for services.**
- **JWTs** — short-lived tokens from login, valid for `JWT_LIFETIME_SECONDS`
  (default **7 days**). Suitable for interactive tools; there is no refresh
  endpoint, so log in again when one expires.

### 1a. Create an API key (recommended)

Sign in to the UI, open **API keys**, and create one with a recognizable name and
(optionally) an expiry. The secret is shown **once** — copy it into your service's
secret manager. The same thing over HTTP, using a JWT you already hold:

```bash
curl -sS -X POST http://localhost:8080/api/api-keys \
  -H "Authorization: Bearer $JWT" \
  -H 'Content-Type: application/json' \
  -d '{"name":"billing-service prod"}'
```

```json
{
  "apiKey": { "id": "3", "name": "billing-service prod", "prefix": "osk_7Fq2pX",
              "createdAt": "2026-10-04T09:00:00Z", "lastUsedAt": null,
              "expiresAt": null, "revokedAt": null },
  "secret": "osk_7Fq2pX...43-chars"
}
```

Send the secret exactly like a JWT:

```http
Authorization: Bearer osk_7Fq2pX...43-chars
```

A key authenticates **as its owner** and inherits that user's roles, so create a
dedicated service user and add it to the project with the least role it needs
(`viewer` is enough to read). List keys with `GET /api/api-keys` and revoke with
`DELETE /api/api-keys/{id}`; revocation takes effect immediately.

### 1b. Or log in as a dedicated consumer user

Use a bot/service account rather than a person's login. Register it:

```bash
curl -sS -X POST http://localhost:8080/api/users \
  -H 'Content-Type: application/json' \
  -d '{
        "user": {
          "username": "billing-service",
          "email": "billing-service@example.com",
          "password": "use-a-secret-manager"
        }
      }'
```

The response includes a token, but for a long-lived consumer you should log in
separately. A fresh user can only read projects they belong to, so a team/project
admin must add the consumer (viewer is enough to read) via *Team → People* or
*Project → Settings → Members* in the UI. In the local demo setup, newly
registered users are automatically added to the shared `default` project as
`member`.

### 1c. Exchange credentials for a JWT

```bash
curl -sS -X POST http://localhost:8080/api/users/login \
  -H 'Content-Type: application/json' \
  -d '{"user":{"email":"billing-service@example.com","password":"use-a-secret-manager"}}'
```

```json
{
  "user": {
    "email": "billing-service@example.com",
    "token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9....",
    "username": "billing-service",
    "bio": null,
    "image": null
  }
}
```

Send it on every request:

```http
Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9....
```

Verify it works and confirm which projects you can see:

```bash
curl -sS http://localhost:8080/api/me \
  -H "Authorization: Bearer $TOKEN"
```

```json
{
  "id": "7",
  "username": "billing-service",
  "email": "billing-service@example.com",
  "teams":    [{ "id": "1", "slug": "default", "name": "Default", "role": "member" }],
  "projects": [{ "id": "2", "teamId": "1", "slug": "default", "name": "Default", "role": "member" }]
}
```

> Failures return `{"error":"...","code":"..."}`. The `code` is stable and
> machine-readable: `401 {"error":"unauthorized","code":"unauthorized"}` for a
> missing/expired token,
> `401 {"error":"invalid credentials","code":"unauthorized"}` for a bad login,
> `403 {"error":"forbidden","code":"forbidden"}` for insufficient role, and
> `404 {"error":"...","code":"not_found"}` for unknown or unassigned resources.

---

## 2. Discover the project id

Registry routes are `/api/projects/{project}/entries…`, and `{project}` is the
**numeric project id** (not the slug). Read it from `/api/me` (or `GET
/api/projects`) and keep it in the consumer's configuration — the id is stable,
the slug is for humans.

```bash
PROJECT_ID=$(curl -sS http://localhost:8080/api/me \
  -H "Authorization: Bearer $TOKEN" \
  | jq -r '.projects[0].id')
```

---

## 3. Find the entry id

Entries are addressed by id in the resolve endpoint. Look one up by `kind` +
`name`. `q` is a **case-insensitive substring** match on the name, so match it
exactly on the client:

```bash
curl -sS "http://localhost:8080/api/projects/$PROJECT_ID/entries?kind=config&q=checkout&status=active&limit=50" \
  -H "Authorization: Bearer $TOKEN"
```

```json
{
  "entries": [
    {
      "id": "12",
      "projectId": "2",
      "kind": "config",
      "name": "checkout",
      "description": "Checkout feature flags",
      "visibility": "project",
      "status": "active",
      "archivedAt": null,
      "createdBy": "7",
      "createdAt": "2026-09-10T09:00:00Z",
      "updatedAt": "2026-09-13T16:20:00Z"
    }
  ]
}
```

Query parameters: `kind=config|template|prompt`, `tag`, `status=active|archived`,
`starred=true`, `q`, `limit` (1–100), `offset`.

**Cache the entry id.** It only changes if the entry is deleted and recreated, so
resolving on each fetch is a single request.

---

## 4. Resolve the content

`GET /api/projects/{project}/entries/{id}/resolve` returns the version's content
inline.

```bash
curl -sS "http://localhost:8080/api/projects/$PROJECT_ID/entries/12/resolve?tag=prod" \
  -H "Authorization: Bearer $TOKEN"
```

```json
{
  "number": 3,
  "content": "{\"enabled\":true,\"provider\":\"stripe\"}",
  "format": "json",
  "contentHash": "3f1c9b0e...",
  "message": "Enable Stripe for prod",
  "authorId": "7",
  "createdAt": "2026-09-13T16:20:00Z"
}
```

Resolution rules:

| Request | Result |
| --- | --- |
| `?tag=prod` and the tag is assigned | that tag's version |
| `?tag=prod` and the tag is **not** assigned to this entry | `404` |
| no `tag` | the newest version |
| entry does not exist / not visible to the caller | `404` |

Notes:

- Tag names are normalized: trimmed, lowercased, max 64 chars,
  `[a-z0-9._-]` only. `Prod` and `" prod "` both resolve as `prod`.
- The same rules apply to all three kinds. Parse `content` according to
  `format` (`text`, `json`, `yaml`, `markdown`) — the API returns raw text.
- `number`, `contentHash`, and `createdAt` identify the exact immutable snapshot;
  use `number`/`contentHash` as a cache key and to detect changes.

To fetch a specific version instead of resolving, use
`GET /api/projects/{project}/entries/{id}/versions/{number}` (same body shape) or
list history with `GET …/versions` (summaries, no content).

---

## 5. End-to-end example

> The seeded demo project (`db/seed/registry_demo.sql`) has `config/feature-flags`,
> `prompt/support-reply`, and `template/invoice-email`; swap the `q=` value and the
> `select(.name == …)` match accordingly.

```bash
#!/usr/bin/env bash
set -euo pipefail
API="${API:-http://localhost:8080}"

TOKEN=$(curl -sS -X POST "$API/api/users/login" \
  -H 'Content-Type: application/json' \
  -d "{\"user\":{\"email\":\"$REGISTRY_USER\",\"password\":\"$REGISTRY_PASSWORD\"}}" \
  | jq -r '.user.token')

PROJECT_ID="${REGISTRY_PROJECT_ID:-$(curl -sS "$API/api/me" \
  -H "Authorization: Bearer $TOKEN" | jq -r '.projects[0].id')}"

ENTRY_ID=$(curl -sS "$API/api/projects/$PROJECT_ID/entries?kind=config&q=checkout&status=active" \
  -H "Authorization: Bearer $TOKEN" \
  | jq -r '.entries[] | select(.name == "checkout") | .id' | head -n1)

curl -sS "$API/api/projects/$PROJECT_ID/entries/$ENTRY_ID/resolve?tag=prod" \
  -H "Authorization: Bearer $TOKEN"
```

### TypeScript

```ts
type Resolved = { number: number; content: string; format: string; contentHash: string };

async function resolve(
  api: string,
  auth: { email: string; password: string },
  projectId: string,
  kind: 'config' | 'template' | 'prompt',
  name: string,
  tag?: string,
): Promise<Resolved> {
  const login = await fetch(`${api}/api/users/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ user: auth }),
  });
  const token = (await login.json()).user.token as string;
  const headers = { Authorization: `Bearer ${token}` };

  const list = await fetch(
    `${api}/api/projects/${projectId}/entries?kind=${kind}&q=${encodeURIComponent(name)}&status=active`,
    { headers },
  );
  const { entries } = (await list.json()) as { entries: { id: string; name: string }[] };
  const entry = entries.find((candidate) => candidate.name === name);
  if (!entry) throw new Error(`no ${kind} named ${name}`);

  const query = tag ? `?tag=${encodeURIComponent(tag)}` : '';
  const resolved = await fetch(
    `${api}/api/projects/${projectId}/entries/${entry.id}/resolve${query}`,
    { headers },
  );
  if (!resolved.ok) throw new Error(`resolve failed: ${resolved.status}`);
  return (await resolved.json()) as Resolved;
}
```

---

## Reference

### Auth and discovery

| Method | Path | Purpose |
| --- | --- | --- |
| `POST` | `/api/users/login` | Exchange email/password for a JWT |
| `POST` | `/api/users` | Register a user (open) |
| `GET` | `/api/me` | Current user + teams + projects (ids and roles) |
| `GET` | `/api/projects` | Projects visible to the caller |
| `POST` | `/api/api-keys` | Create a machine credential (returns the secret once) |
| `GET` | `/api/api-keys` | List the caller's keys (metadata only) |
| `DELETE` | `/api/api-keys/{id}` | Revoke a key |

### Reading

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/projects/{project}/entries` | List/search entries |
| `GET` | `/api/projects/{project}/entries/{id}` | Entry metadata + latest summary + tags |
| `GET` | `/api/projects/{project}/entries/{id}/resolve` | Resolve content by `?tag=` or newest |
| `GET` | `/api/projects/{project}/entries/{id}/versions` | Version history (summaries) |
| `GET` | `/api/projects/{project}/entries/{id}/versions/{number}` | A specific version with content |
| `GET` | `/api/projects/{project}/tags` | Project tag catalogue |

### Publishing (CI, admin tooling)

| Method | Path | Body |
| --- | --- | --- |
| `POST` | `/api/projects/{project}/entries` | `{ "kind", "name", "content", "format?", "description?", "message?" }` |
| `POST` | `/api/projects/{project}/entries/{id}/versions` | `{ "content", "format?", "message?", "baseVersion?" }` |
| `PUT` | `/api/projects/{project}/entries/{id}/tags/{tag}` | `{ "version": 3 }` |

Saving content that differs from the latest version appends a new immutable
version; identical content is a no-op (`created: false`). Moving a tag is how you
promote or roll back. `baseVersion` enables optimistic concurrency — a mismatch
returns `409`.

### Status codes

| Status | Meaning |
| --- | --- |
| `200` | Success |
| `401` | Missing/expired token (`{"error":"unauthorized","code":"unauthorized"}`) |
| `403` | Authenticated but lacking the required role |
| `404` | Unknown project/entry, or a tag not assigned to the entry |
| `409` | Version conflict (stale `baseVersion`) |
| `422` | Request validation failed (see `details`) |

# Generated TypeScript client

The API's typed endpoint contracts can be exported without starting Dream or connecting
to PostgreSQL. The exported OpenAPI 3.1 document is the input to
[`@hey-api/openapi-ts`](https://heyapi.dev/docs/openapi/typescript/get-started), which
generates TypeScript models and a Fetch-based SDK.

## Prerequisites

- The OCaml development dependencies described in [setup.md](setup.md).
- Node.js 22.18 or newer.
- npm 10 or newer.

The Hey API dependency is pinned exactly in `client/package.json`. Upgrade it
deliberately and review its migration notes before changing the version.

## Export OpenAPI without running the server

From the repository root:

```sh
dune exec ./scripts/export_openapi.exe -- \
  --output openapi.json \
  --server-url http://localhost:8080
```

The command constructs contract-only service implementations. They are never invoked;
they exist only so the same endpoint declarations used by the server produce the
document. Consequently, exporting does not require `DATABASE_URL` or a running database.

`--server-url` controls the document's `servers` entry. The
generated `openapi.json` is ignored by Git because it is reproducible.

## Generate the client

```sh
cd client
npm install
npm run generate
npm run typecheck
```

`npm run generate` first exports `../openapi.json`, then runs Hey API using
`openapi-ts.config.ts`. Output is written to `client/src/generated` and is
ignored by Git. Treat that directory as a generated dependency; do not edit its
files manually.

Run the complete reproducibility check with:

```sh
npm run check
```

During development, `make dev-ui` regenerates the client on startup and keeps a
watcher on the running API's `/openapi.json`, so backend edits that change the
contract refresh the client without a manual step. Use `make client-watch` when
the UI runs outside `make dev-ui`.

## Authentication

Every authenticated endpoint declares the same OpenAPI HTTP bearer scheme
(`BearerAuth`). The generated client formats the `Authorization: Bearer <jwt>` header
itself, so pass the raw JWT as the client's `auth` value:

```ts
client.setConfig({ auth: () => tokenStore.get() });
```

## Enums and closed sets

A DTO field whose values are a closed set should document them, not just
`type: string`, so the generated client gets a union. Add the ppx attribute:

```ocaml
type entry = {
  kind : string; [@openapi.enum "config,template,prompt"]
  (* ... *)
}
```

Hey API then generates `kind: 'config' | 'template' | 'prompt'`, and the UI uses
that union instead of a hand-maintained list (`ui/src/api/vocab.ts` derives its
option arrays from it). On an `option` field the constraint is applied to the
concrete branch of its `anyOf`, so `visibility?: 'project' | 'private' | null`.
Changing a backend `enum` then fails the UI typecheck rather than drifting.

## Identifiers and JavaScript numbers

Database identifiers are 64-bit and can exceed `Number.MAX_SAFE_INTEGER`, so DTO fields
of type [`Id.t`](dto-convention.md) are documented as JSON strings and the generated
TypeScript client uses `string` for them, including path parameters. Counts and version
numbers stay integers. A DTO that needs a large integer that is not an identifier uses
`[@openapi.format "int64"]` and should follow the same string convention.

A field carrying `[@openapi.brand "ProjectId"]` is documented as a shared
component named `ProjectId` and flagged `x-brand: true`. The generated client
therefore has a named alias, but it stays structural:

```ts
export type ProjectId = string;
```

Nominality is a data-layer concern, not a projection concern, so it is applied
by hand at the boundary rather than patched into the generated output.
`ui/src/api/ids.ts` derives the branded types from those aliases and owns the
coercions:

```ts
export type ProjectId = WireProjectId & { readonly __brand: 'ProjectId' };
export const asProjectId = (value: string): ProjectId => value as ProjectId;
```

Every identifier kind gets one, so an `EntryId` cannot be passed where a
`ProjectId` is expected. Because the generated models use plain `string`, an id
read from a payload is coerced on the way into the typed layer:

```ts
import { asProjectId } from '../api/ids';

const projectId = asProjectId(params.project ?? '');
```

The coercions are hand-written (one line per identifier kind) rather than
generated; adding an identifier kind means adding a line there alongside the
backend annotation.

## CI

The client contract is verified end to end by `make check-client`, which
exports the OpenAPI document, regenerates the client, typechecks it, and then
builds the UI against the freshly generated SDK:

```sh
make check-client
```

That target runs `npm ci && npm run check` in `client/` and `npm ci && npm run
build` in `ui/`. CI runs it in the same job as `make check`, after the OCaml
dependencies are installed, so a contract change that breaks a consumer fails
the build. `make check` separately validates the document's structure with
`Orest_web_testing.Openapi_assert` (resolved `$ref`s, unique operation ids,
documented responses, matching path parameters, defined security schemes), so
contract bugs are caught even without Node.

## Query hooks and runtime validation

Besides the fetch SDK and the models, the generated client contains a TanStack
Query layer (`@tanstack/react-query.gen.ts`) and Zod schemas (`zod.gen.ts`),
emitted by the `'@tanstack/react-query'` and `'zod'` plugins in
`openapi-ts.config.ts`. The UI consumes them through the `@api/query` and
`@api/zod` path aliases; see [Frontend data layer](frontend-data-layer.md) for
the query, error, and validation conventions.

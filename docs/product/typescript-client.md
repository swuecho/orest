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
`openapi-ts.config.ts`. Two post-processing scripts run immediately after
(see `generate:client` in `client/package.json`) and rewrite the generated
output: `scripts/brand_types.mjs` turns each `x-brand` alias into a nominal type
in both `types.gen.ts` and `zod.gen.ts`, and `scripts/generate_routes.mjs` writes
`routes.gen.ts`. Output is written to
`client/src/generated` and is ignored by Git. Treat that directory as a generated
dependency; do not edit its files manually.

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

A field carrying `[@openapi.brand "ProjectId"]` is emitted as a shared component
with `x-brand: true`, and `scripts/brand_types.mjs` rewrites the alias into a
nominal type:

```ts
export type ProjectId = string & { readonly __brand: 'ProjectId' };
```

Every identifier kind is branded, so an `EntryId` cannot be passed where a
`ProjectId` is expected. The matching Zod alias validates a string but casts its
output, so `zProject.parse(value).id` is a `ProjectId` and a validated payload is
assignable to the generated model. Convert an untrusted string with the coercion
from `@api/routes` at the boundary where it enters the typed layer:

```ts
import { asProjectId } from '@api/routes';

const projectId = asProjectId(params.project ?? '');
```

## Typed route builders

The UI does not assemble API URLs by hand. `scripts/generate_routes.mjs` reads
the contract and emits `client/src/generated/routes.gen.ts`, a `routes` object
with one builder per operation id whose parameters are the branded path types:

```ts
import { routes } from '@api/routes';

routes.getProjectRegistryEntry({ project, id }); // /api/projects/42/entries/7
```

Every builder URI-encodes its parameters. The generated SDK builds the same
URLs internally; use the builders when a caller needs the URL itself, such as a
hand-written fetch, a redirect, or a test.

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

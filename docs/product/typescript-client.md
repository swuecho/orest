# Generated TypeScript client

The API's typed endpoint contracts can be exported without starting the server or connecting
to PostgreSQL. The exported OpenAPI 3.1 document is the input to
[`@hey-api/openapi-ts`](https://heyapi.dev/docs/openapi/typescript/get-started), which
generates TypeScript models and a Fetch-based SDK.

## Prerequisites

- The OCaml development dependencies described in [setup.md](setup.md).
- Node.js 22.18 or newer.
- npm 10 or newer.

Pin the Hey API dependency exactly in the client project's `package.json`, and
review its migration notes before changing the version.

## Export OpenAPI without running the server

An application's contract tool is one call to `Orest_web_tools.Cli.run` (see
`orest-web/tools/cli.mli`); its `openapi` command writes the document:

```sh
dune exec ./bin/api_tool.exe -- openapi \
  --output openapi.json \
  --server-url http://localhost:8080
```

The command reads the operation specs the server implements and calls no service, so
exporting does not require `DATABASE_URL` or a running database.

`--server-url` controls the document's `servers` entry. The
generated `openapi.json` is ignored by Git because it is reproducible.

## Generate the client

Keep the client in its own npm project (say `client/`) whose `generate` script
exports `../openapi.json` with the command above and then runs Hey API with an
`openapi-ts.config.ts` naming that file as its input. Write the output to a
directory ignored by Git, such as `client/src/generated`, and treat it as a
generated dependency: never edit its files by hand.

```sh
cd client
npm install
npm run generate
npm run typecheck
```

## Authentication

Every authenticated endpoint declares the same OpenAPI HTTP bearer scheme
(`BearerAuth`). The generated client formats the `Authorization: Bearer <jwt>` header
itself, so pass the raw JWT as the client's `auth` value:

```ts
client.setConfig({ auth: () => tokenStore.get() });
```

## Enums and closed sets

A DTO field whose values are a closed set should document them, not just
`type: string`, so the generated client gets a union. Write the set as a union of literals:

```ocaml
type entry = {
  kind : string; [@check "'config' | 'template' | 'prompt'"]
  (* ... *)
}
```

Hey API then generates `kind: 'config' | 'template' | 'prompt'`, and a UI uses
that union instead of a hand-maintained list. On an `option` field the constraint is applied to the
concrete branch of its `anyOf`, so `visibility?: 'project' | 'private' | null`.
Changing a backend `enum` then fails the UI typecheck rather than drifting.

## Identifiers and JavaScript numbers

Database identifiers are 64-bit and can exceed `Number.MAX_SAFE_INTEGER`, so DTO fields
that hold a database identifier are documented as JSON strings and the generated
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
by hand at the boundary rather than patched into the generated output. A small
hand-written module (for example `ui/src/api/ids.ts`) derives the branded types from
those aliases and owns the coercions:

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

Run the export, generation, and typecheck in CI after the OCaml build, so a
contract change that breaks a consumer fails the build. Validate the document's
structure in the OCaml tests too, with `Orest_web_testing.Openapi_assert` (resolved
`$ref`s, unique operation ids, documented responses, matching path parameters,
defined security schemes), so contract bugs are caught even without Node.

## Query hooks and runtime validation

Hey API's plugins can also emit a TanStack Query layer and Zod schemas from the
same document (the `'@tanstack/react-query'` and `'zod'` plugins in
`openapi-ts.config.ts`), so a UI's queries and its runtime validation follow the
contract the same way the models do.

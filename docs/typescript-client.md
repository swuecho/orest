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

`--server-url` controls both the document's `servers` entry and Todo response URLs. The
generated `openapi.json` is ignored by Git because it is reproducible.

## Generate the client

```sh
cd client
npm install
npm run generate
npm run typecheck
```

`npm run generate` first exports `../openapi.json`, then runs Hey API using
`openapi-ts.config.ts`. Output is written to `client/src/generated` and is ignored by
Git. Treat that directory as a generated dependency; do not edit its files manually.

Run the complete reproducibility check with:

```sh
npm run check
```

## Authentication

The API uses an `apiKey` security scheme in the `Authorization` header. It is not the
standard Bearer scheme. Supply the complete header value to the generated client:

```text
Token <jwt>
```

Do not pass only the JWT and do not use the `Bearer` prefix unless the server's
authentication protocol is changed too.

## `int64` and JavaScript numbers

The OpenAPI document marks database identifiers and counts with `format: int64`. A
generated TypeScript client may represent those values as `number`, whose exact integer
range ends at `Number.MAX_SAFE_INTEGER`. The current API must either keep externally
visible values within that range or migrate identifiers to JSON strings before relying
on larger PostgreSQL `bigint` values.

## CI

A client-contract job should run these commands after the OCaml tests:

```sh
dune build @all
dune runtest
cd client
npm ci
npm run check
```

This catches missing operation IDs, invalid schemas, generator regressions, and generated
TypeScript compilation failures whenever an endpoint contract changes.

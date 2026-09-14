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

The API exposes two schemes, derived from the endpoints' authentication policies:

- **Registry and workspace** endpoints (`/api/projects/{project}/...`, `/api/teams/...`,
  `/api/me`) declare an OpenAPI HTTP bearer scheme (`BearerAuth`), so the generated
  client formats the header itself. Pass the raw JWT as the client's `auth` value.
- **RealWorld** endpoints declare the RealWorld `Token` scheme (`TokenAuth`), an
  `apiKey` in the `Authorization` header. The generated client passes an `apiKey`
  value through unchanged, so pass the complete header value:

```text
Token <jwt>
```

A client that calls both surfaces, such as the web UI, inspects the scheme it is
asked to satisfy:

```ts
client.setConfig({
  auth: (auth) => {
    const token = tokenStore.get();
    if (!token) return undefined;
    return auth.scheme ? token : `Token ${token}`;
  },
});
```

The `Token` scheme is required for RealWorld compatibility; it is not the
standard Bearer form, so do not send `Bearer` to the RealWorld endpoints and do
not send a bare JWT to any endpoint.

## `int64` and JavaScript numbers

The OpenAPI document marks database identifiers and counts with `format: int64`. A
generated TypeScript client may represent those values as `number`, whose exact integer
range ends at `Number.MAX_SAFE_INTEGER`. The current API must either keep externally
visible values within that range or migrate identifiers to JSON strings before relying
on larger PostgreSQL `bigint` values.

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

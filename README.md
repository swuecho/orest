# orest

A typed-endpoint HTTP framework for OCaml 5 (`orest-web` and companion packages),
together with a PostgreSQL starter template (`starter/`).

The endpoint DSL is the single source of truth: the HTTP router, request decoder,
typed OCaml client, OpenAPI 3.1 document, contract diff/compatibility checks, and
mock server are all derived from the same endpoint specifications.

## Packages

| Package | Location | Purpose |
| --- | --- | --- |
| `orest-web` | `orest-web/`, `support/` | Core typed-endpoint DSL, request decoding, auth policies, JSON error policies, OpenAPI derivation, runtime server, testing harness, and contract CLI tools |
| `orest-http-cohttp` | `support/orest_http_cohttp/` | Standalone HTTP/1.1 server backend over `cohttp-lwt-unix` |
| `orest-web-client-unix` | `support/api_client_unix/` | Lwt/Unix HTTP transport for the typed OCaml client |
| `orest-web-otel` | `support/otel_telemetry/` | OpenTelemetry OTLP/HTTP trace exporter |
| `orest-web-qb` | `support/orest_qb/` | PostgreSQL pool, `qb` query/changeset helpers, transactions, and idempotency store |

## Quick start

Start with the framework quickstart in [`orest-web/README.md`](orest-web/README.md) or
the PostgreSQL template in [`starter/README.md`](starter/README.md).

To build and verify this repository locally:

```sh
docker compose up -d db   # PostgreSQL for starter/ and orest-web-qb tests
make check                # build + tests + format + package-check + repo-check + quickstart-check
make verify               # check + odoc API docs (everything CI enforces)
```

To run only the in-memory HTTP framework tests without PostgreSQL:

```sh
make test-framework
```

## Documentation

- [Your first API in 15 minutes](docs/product/first-api-in-15-minutes.md) — run the
  PostgreSQL starter and add a field, a query parameter, and a test.
- [Framework README (`orest_web`)](orest-web/README.md) — endpoint DSL, codecs,
  authentication, error policies, middleware, and server runtime.
- [Product documentation](docs/product/README.md) — setup, architecture, API
  conventions, database integration, and testing.
- [OCaml curriculum](docs/learning/README.md) — language, type system, modules, GADTs,
  concurrency, and PPX guides.
- [Decision records](docs/decisions/README.md) — architectural choices and rejected
  alternatives.
- [Documentation index](docs/README.md) — where new documents belong.
- [AGENTS.md](AGENTS.md) — contributor and agent contract: invariants, commands, and
  review workflow.

Two maps are generated from the source tree and verified by `make check`:

- [`docs/product/architecture-map.md`](docs/product/architecture-map.md) — library
  dependency map (`make architecture`).
- [`docs/product/module-map.md`](docs/product/module-map.md) — module reading map: one
  row per `.mli` interface with its first doc line (`make module-map`).

Run `make docs` to build the browsable `odoc` API reference; `odoc` warnings are fatal.

## Project layout

```text
orest-web/                   orest-web: typed-endpoint DSL, codecs, auth, error policies
orest-web/runtime/           orest-web.runtime: serving, middleware, probes, shutdown
orest-web/client/            orest-web.client: typed OCaml client interpreter
orest-web/env/               orest-web.env: optional environment-backed server settings
orest-web/testing/           orest-web.testing: in-process HTTP harness and assertions
orest-web/tools/             orest-web.tools: OpenAPI export, contract diff, mock server CLI
orest-web/examples/starter/  In-memory notes API example (no database)
starter/                     PostgreSQL notes API template (orest-web + qb)
support/orest_http_cohttp/   orest-http-cohttp: standalone Cohttp HTTP/1.1 backend
support/api_client/          orest-web.api_client: transport-neutral HTTP client types
support/api_client_unix/     orest-web-client-unix: Lwt/Unix HTTP client transport
support/api_contract_diff/   orest-web.api_contract_diff: OpenAPI breaking-change checker
support/app_kernel/          orest-web.app_kernel: App_error, App_effect, App_telemetry
support/dto_support/         orest-web.dto_support: Json_field and Timestamp wire types
support/env_config/          orest-web.env_config: applicative environment-variable loading
support/lifecycle/           orest-web.lifecycle: scoped resources and transaction scopes
support/openapi/             orest-web.openapi: operation contract, JSON Schema, OpenAPI renderer
support/orest_qb/            orest-web-qb: PostgreSQL pool, qb helpers, idempotency store
support/otel_telemetry/      orest-web-otel: OTLP/HTTP trace exporter
support/ppx_openapi_schema/  orest-web.ppx_openapi_schema: compile-time JSON Schema derivation
support/validation/          orest-web.validation_support: validation primitives
docs/product/                Framework setup, architecture, and guides
docs/learning/               OCaml language and engineering curriculum
docs/decisions/              Dated decision records
AGENTS.md                    Contributor and agent contract
```

## License

MIT — see [LICENSE](LICENSE).

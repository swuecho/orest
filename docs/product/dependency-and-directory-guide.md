# Dependency and directory guide

This repository holds a reusable framework (`orest-web` and its companion packages)
and two applications built on it: the in-memory example under
`orest-web/examples/starter/` and the PostgreSQL template under `starter/`.
Dependencies point inward: applications depend on the framework, the framework
core depends on neutral support libraries, and only the outermost layer knows the
HTTP server backend.

## Dependency map

```text
                 starter/bin, orest-web/examples/starter/bin
                                   |
                   +---------------+----------------+
                   v                                v
       starter/src (starter_app)            orest_web_runtime
                   |                          |          |
                   v                          v          v
              orest_qb ──────────────────> orest_web   orest_http_cohttp
                                              |           (cohttp-lwt-unix)
             +----------------+---------------+---------------+
             v                v               v               v
        app_kernel    validation_support  dto_support      openapi

orest_web_client ──> orest_web, api_client
orest_web_testing ─> orest_web, orest_web_client, api_client
orest_web_tools ───> orest_web_runtime, api_contract_diff
otel_telemetry ────> app_kernel, api_client_unix
```

Arrows mean "may depend on." The generated
[architecture map](architecture-map.md) is the exact graph, rebuilt from the
`(libraries ...)` fields by `make fix`. The composition root (`bin/main.ml` of each
application) is the only place that knows the settings, the database pool, and the
endpoint list at the same time.

## Enforced rules

`make architecture-rules` (part of `make check`) fails when a library lists a
forbidden dependency. The rules live in `forbidden_external_deps` in
[`scripts/architecture_map.ml`](../../scripts/architecture_map.ml):

- `orest_web` (the core), `orest_web_client`, `orest_web_testing`, and `api_client`
  must not list `cohttp-lwt-unix`. The core runs endpoints over `Http` values only,
  and the client and the in-process harness stay linkable without a server.
- `cohttp-lwt-unix` belongs to `orest_http_cohttp` alone
  ([ADR 0009](../decisions/0009-standalone-http-server-replaces-dream.md)).

`dune-project` also disables implicit transitive dependencies. Every target lists
every library whose modules or types it uses, so code inspecting `Yojson.Safe.t`
declares `yojson` even when a dependency already links it. Declare `lwt` for
promises and `lwt.unix` only when the target needs the operating-system runtime.
These settings enforce visibility, not direction: review a new `(libraries ...)`
entry against the map above instead of adding an outward dependency to resolve an
unbound module.

## Directories

### `orest-web/` (the framework)

- `orest_web` (`orest-web`) is the typed-endpoint DSL; see its
  [README](../../orest-web/README.md). `Route`, `Scalar_codec`, and
  `Request_decoder` type request inputs; `Api_codec` pairs JSON conversion with
  schemas; `Authentication` derives handler contexts and security schemes;
  `Response` holds success responses; `Spec` describes an endpoint and derives its
  contract, and `Endpoint.implement` attaches a handler; `Error_policy` holds the
  error policy value and the framework status mapping; `Request_body` decodes
  bounded bodies; and `Http` is the transport-neutral request and response the
  whole core runs over.
- `orest_web_runtime` (`orest-web.runtime`, `runtime/`) is the serving half.
  `Server`, `Server_settings`, `Server_shutdown`, and `Signals` own the listening
  socket, plain settings, and drained shutdown on `SIGINT`/`SIGTERM`; `Cors`,
  `Security_headers`, `Rate_limit`, `Request_log`, `Request_telemetry`,
  `Request_trace`, `Request_deadline`, `Compression`, and `Conditional_get` own the
  middleware; `Router` serves `Endpoint.t` lists as routes with the
  `404`/`405`/`HEAD` fallbacks; `Health`, `Api_docs`, and `Contract_mock` supply
  probes, documentation, and the mock server. `Request_id` and `Endpoint_operation`
  carry correlation and the matched operation as `Http.Field`s on the request.
  `Server.run` serves the stack through `orest_http_cohttp`.
- `orest_web_client` (`client/`) is the typed OCaml client interpreter; see
  [the OCaml client](ocaml-client.md).
- `orest_web_env` (`env/`) is the optional environment-backed settings helper, the
  only part of the framework that depends on `env_config`.
- `orest_web_testing` (`testing/`) owns `Http_harness` (in-process requests against
  any `Http.handler`), `Http_assert`, `Client_assert`, `Openapi_assert`, and
  `Conformance`.
- `orest_web_tools` (`tools/`) owns the contract command line (`Cli.run`): the
  OpenAPI export, the route, schema, and error indices, the contract and convention
  checks, and the mock server, over any operation list.
- `test/` holds the framework's own tests. They depend on nothing from any
  application: fixtures use a local principal type and inline codecs.

### `support/`

First-party, business-neutral packages:

- `app_kernel`: `App_error`, `App_effect`, and `App_telemetry`, shared by every
  layer. It is wrapped; `Orest_web` re-exports `App_effect` and `App_error`,
  together with `Validation` from the likewise wrapped `validation_support`
  (`validation/`).
- `dto_support`: the wire-level `Json_field` (the tri-state value for PATCH
  semantics), re-exported by `Orest_web`.
- `openapi`: the API description, framework-neutral. `Api_contract` is the HTTP
  operation metadata, `Openapi_schema_runtime` the constructors generated schemas
  use, `Json_schema` the validator for that schema subset, and `Openapi_document`
  renders contracts as an OpenAPI document. Consumers add `-open Openapi`.
- `ppx_openapi_schema`: compile-time schema and codec derivation. Runtime rendering
  does not belong in the PPX.
- `api_client` and `api_client_unix` (`orest-web-client-unix`): the
  transport-neutral exchange type and its Lwt/Unix network transport.
- `api_contract_diff`: the OpenAPI breaking-change checker behind the contract tools.
- `env_config`: applicative environment-variable loading that reports every invalid
  variable together.
- `lifecycle`: `Scoped_resource` and `Transaction_scope`, acquire-use-release scopes;
  see [scoped resource lifecycle](scoped-resource-lifecycle.md).
- `orest_http_cohttp` (`orest-http-cohttp`): the HTTP/1.1 wire server.
- `orest_qb` (`orest-web-qb`): the PostgreSQL pool, qb statements and changesets run
  as `App_effect` values, scoped transactions, readiness, Caqti error
  classification, and the shared idempotency store.
- `otel_telemetry` (`orest-web-otel`): the OTLP/HTTP trace exporter.

Support packages must not depend on the framework's runtime, an application, or an
HTTP server, except where their purpose is serving (`orest_http_cohttp`) or the
database (`orest_qb`, which depends on the `orest_web` core).

### `starter/` and `orest-web/examples/starter/` (applications)

`starter/` is the PostgreSQL template: `src/notes.ml` holds the table, the wire
types, and the endpoints; `bin/main.ml` is the composition root; `db/migrations/`
holds forward-only schema changes; and `test/` drives the same handler
`Server.run` serves, in process, against a database of its own. The example under
`orest-web/examples/starter/` is the same API kept in memory, with no database. See
[your first API in 15 minutes](first-api-in-15-minutes.md).

### `test/`, `scripts/`, `docs/`

- `test/` (at the root) tests the support libraries (`App_effect`, `Env_config`,
  `Scoped_resource`, the schema PPX) and the repository scripts.
- `scripts/` holds the repository tools behind `make`: the architecture and module
  maps, layer rules, hygiene, the documentation graph, and scaffolding.
- `docs/` is the documentation graph; see the [reading guide](reading-guide.md).

## Where should new code go?

```text
Reusable endpoint DSL, codec, or error behaviour?   → orest-web/
Serving, middleware, or process plumbing?           → orest-web/runtime/
Test helper for any Http.handler?                   → orest-web/testing/
Contract command-line behaviour?                    → orest-web/tools/
Business-neutral technical package?                 → support/
An application's endpoints, tables, and wiring?     → starter/ (or your own app)
```

When a change appears to require an inward library to import an outward one,
introduce a neutral type or a function argument instead of reversing the
dependency direction.

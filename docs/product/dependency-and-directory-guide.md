# Dependency and directory guide

This repository is a modular monolith. Business dependencies point inward,
while executable HTTP and PostgreSQL adapters remain at the outside.

## Dependency map

```text
                            bin/main
                   /            |             \
                  v             v              v
        web feature libs  web framework  infrastructure
                  |             |              |
                  +-------------+              |
                  |                            |
                  v                            |
             application                      |
                  |                            |
                  +-----------> ports <--------+
                                  |
                                  v
                               domain

web framework ───────────> support/openapi
feature DTO schemas ─────> support/openapi
schema compilation ──────> support/ppx_openapi_schema
input validation ────────> support/validation
```

Arrows mean “may depend on.” A lower-level package must not import a package
above it. `bin/main.ml` is the composition root and is the only place expected
to know concrete services, repositories, controllers, and runtime
configuration at the same time.

## Compiler-enforced visibility

`dune-project` disables implicit transitive dependencies. Every target must list
all libraries whose modules or public types it uses, including tests and tools.
For example, code inspecting `Yojson.Safe.t` must declare `yojson` even if it
already depends on a DTO library. Declare `lwt` for promises and `lwt.unix`
only when the target needs the operating-system runtime.

Application layers, HTTP features, composition, and test support are wrapped.
Consumers use their generated namespaces or explicitly open them in Dune flags;
a feature cannot silently contribute a global `Controller` or `App` module.
Neutral support libraries retain their existing public module names.

Service interfaces expose private records: controllers can invoke operations,
but service construction goes through `create` with narrow outbound ports.
The explicit `Orest_application` module lists the public application API;
add new service aliases there deliberately. `Application_result` stays out of
that namespace and is marked private in Dune.

These settings enforce visibility, not the dependency policy itself. Review
new `(libraries ...)` entries against the map above instead of adding an
outward dependency just to resolve an unbound module.

## Directories

### `lib/domain`

Framework-independent business values and entities. Put opaque identifiers,
validated scalar types, and core records here.

Allowed dependencies: OCaml standard library and small value-oriented
libraries such as `ptime`.

Must not depend on application services, ports, HTTP servers, PostgreSQL, DTOs, or
support packages concerned with HTTP/OpenAPI.

### `lib/application`

Use cases, security policy, input structures, and service interfaces.
Application code coordinates domain values through ports and returns
`App_error` values.

Allowed dependencies: `lib/domain`, `lib/ports`, and general-purpose runtime
libraries such as Lwt.

Must not depend on HTTP servers, PostgreSQL repositories, SQL-generated modules, or
web DTOs.

### `lib/ports`

Interfaces required by application services. A port describes what the
application needs, not how PostgreSQL or another adapter provides it.

Allowed dependencies: `lib/domain` and application-level error/value types.

Must not expose Caqti connections, SQL rows, HTTP requests, or DTOs.

### `lib/infrastructure`

Concrete adapters for PostgreSQL, qb-generated queries, token signing, and
password hashing. Translate database rows into domain values at this boundary.
The business-neutral mechanics live in `support`: `Database` is
`Orest_qb.Database`, and the token and password adapters map
domain identifiers and opaque strings onto `Jwt_hs256` and `Argon2id`.
Secrets stay here, behind narrow ports consumed by application services.

Allowed dependencies: domain, ports, application errors, Caqti, and generated
query/runtime packages.

Do not place business validation or HTTP response decisions here.

### `orest-web` (the framework)

The reusable framework is a top-level package, independent of this application:

- `orest_web` is the typed-endpoint DSL, packaged as `orest-web`; see its
  [README](../../orest-web/README.md). `Route`, `Scalar_codec`, and
  `Request_decoder` type request inputs; `Api_codec` pairs JSON conversion with
  schemas; `Authentication` derives handler contexts and security schemes;
  `Response` holds success responses; `Spec` describes an endpoint and derives its contract, and `Endpoint.implement` attaches a handler; `Error_policy`
  holds the error policy value and the framework status mapping;
  `Request_body` decodes bounded JSON bodies; and `Http` is the transport-neutral
  request and response the whole core runs over. The core has no dependency on
  serving, and `make architecture-rules` fails if it lists `cohttp-lwt-unix`.
- `orest_web_runtime` is the serving half, packaged as `orest-web.runtime`.
  `Server`, `Server_settings`, `Server_shutdown`, and `Signals` own the listening
  socket, plain settings, and drained shutdown on `SIGINT`/`SIGTERM`; `Cors`,
  `Security_headers`, `Rate_limit`, `Request_log`, `Request_telemetry`,
  `Request_trace`, and `Request_deadline` own the middleware; `Router` supplies
  the `404`/`405`/`HEAD` fallbacks; `Health`, `Api_docs`, and `Contract_mock`
  supply probes, documentation, and the mock server. `Router` also serves `Endpoint.t`
  lists as routes and supplies the in-process `transport`, and `Request_id` and
  `Endpoint_operation` carry correlation and the matched operation as `Http.Field`s
  on the request. `Server.run` serves the stack through `orest_http_cohttp`
  (`orest-http-cohttp`), the only library that links `cohttp-lwt-unix`.
- `orest_web_env` is the optional environment-backed settings helper. It is the
  only part of the framework that depends on `env_config`, so the core
  `orest_web` can be embedded with programmatic `Server_settings`.
- `orest_web_tools` owns the contract tools' command line (`Cli.run`): the OpenAPI
  export, the route, schema, and error indices, the contract and convention checks, and
  the mock server, over any operation list. `scripts/api_tool.ml` is this
  application's instance of it.
- `orest_web_testing` owns `Http_harness`, in-process requests
  against any `Http.handler` for test suites; the application harness under
  `test/support` builds on it.

### `lib/api` (the wire contract)

`orest_api` holds the application's DTOs and one spec per operation
(`Account_api`, `Api_key_api`, `Registry_api`, `Workspace_api`), with
`Api_security` documenting the bearer scheme. It
depends on the framework core, the domain, and the application's input and view
types, and on no server or adapter (`make architecture-rules` fails if it lists
`cohttp-lwt-unix`), so a client can link it. Each controller's `endpoints` is a list of
`Endpoint.deferred` values pairing a spec with its handler, and `App.contracts` reads
the specs out of those lists without wiring a service.

### `lib/web` (feature libraries)

The controllers that implement those specs:

- `orest_account_web` implements the account and API-key specs.
- `orest_workspace_web` implements the team, project, membership, and tag specs.
- `orest_registry_web` implements the registry entry specs.

This split is enforced by Dune: the framework cannot import a feature module,
while each feature explicitly depends on the framework. In particular,
`Endpoint` depends on the generic `Authentication` policy and has no knowledge
of the application's principals, token syntax, error schemas, or responders.

Within the feature libraries:

- `*_dto` owns wire types, codecs, schemas, and DTO conversions.
- `*_endpoint` assembles typed endpoint body descriptors.
- `*_controller` authenticates/parses request inputs and invokes services.

DTOs must remain independent from the HTTP server and `Endpoint`. See
[dto-convention.md](dto-convention.md) for the complete boundary convention.

### `support`

First-party, business-neutral packages that could be reused by another API:

- `app_kernel`: the `App_error` and `App_effect` types shared by every layer, so
  the web framework depends on them without depending on ports or the domain. It is
  wrapped, so a stanza that lists it adds `-open App_kernel`; `Orest_web` re-exports
  both, together with `Validation` from the likewise wrapped `validation_support`.
- `env_config`: applicative environment-variable loading that reports every
  invalid variable together.
- `dto_support`: the wire-level field type `Json_field`, the tri-state value for
  PATCH semantics, re-exported by `Orest_web`. (The RFC 3339 `Timestamp` and the
  integer `Id` wire types live with the domain value types they describe, in
  `Orest_domain`.)
- `orest_qb` (package `orest-web-qb`): the connection pool, qb statements and
  changesets run as `App_effect` values, scoped transactions, readiness, and
  Caqti error classification.
- `postgres_support`: stored-value decoding. Its `ppx/` directory is the
  `ppx_stored_row` rewriter behind `[%stored_row]`.
- `jwt_support`: HS256 tokens with a subject and expiry.
- `argon2_support`: Argon2id hashing in PHC string format.
- `openapi`: the API description, framework-neutral. `Api_contract` is the HTTP
  operation metadata, `Openapi_schema_runtime` the constructors generated schemas
  use, `Json_schema` the validator for that schema subset, and `Openapi_document`
  renders contracts as an OpenAPI document. Consumers add `-open Openapi`.
- `ppx_openapi_schema`: compile-time schema derivation.
- `validation`: framework- and domain-neutral validation composition.

Support packages must not depend on `lib/web`, an HTTP server, repositories, or business
domain modules. Runtime rendering does not belong in the PPX.

### `vendor`

Third-party source copied into this repository. Do not put project-owned
support libraries here. Avoid modifying vendored code except when maintaining
an intentional local patch.

### `bin`

Process entry points and dependency wiring. Construct implementations here;
keep reusable policy and request handling in their owning libraries.

### `db`

`queries/` holds the queries' SQL (one file per repository), `migrations/` contains
immutable, forward-only database changes that are also the schema the queries are
typed from, and `seed/` holds optional idempotent development data.

### `test`

The framework's own tests live in `orest-web/test/` and depend on
nothing from the application: fixtures use a local principal type and inline
codecs. Fast application tests live directly under `test/`. PostgreSQL and external contract flows
live under `test/integration/`. Shared fixtures should model domain inputs,
not expose repository implementation details unnecessarily.

## Where should new code go?

```text
Business value or invariant?             → lib/domain
Use case or business validation?          → lib/application
Interface needed by a use case?           → lib/ports
PostgreSQL/Caqti implementation?          → lib/infrastructure
Wire type, route, or operation spec?      → lib/api
Handler for an operation?                 → lib/web
Reusable first-party technical package?   → support
Externally maintained copied source?       → vendor
Process construction or startup?           → bin
```

When a change appears to require an inward package to import an outward one,
introduce a narrow port or neutral data type instead of reversing the
dependency direction.

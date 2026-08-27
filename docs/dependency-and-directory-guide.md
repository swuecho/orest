# Dependency and directory guide

This repository is a modular monolith. Business dependencies point inward,
while executable HTTP and PostgreSQL adapters remain at the outside.

## Dependency map

```text
                         bin/main
                        /        \
                       v          v
                 lib/web      lib/infrastructure
                    |               |
                    v               |
               lib/application     |
                    |               |
                    +-----> lib/ports
                              |
                              v
                         lib/domain

lib/web/endpoint ──> support/api_contract
lib/web/api_docs ──> support/openapi_document ──> support/api_contract
DTO schema code ───> support/openapi_schema
schema compilation ─> support/ppx_openapi_schema
input validation ────> support/validation
```

Arrows mean “may depend on.” A lower-level package must not import a package
above it. `bin/main.ml` is the composition root and is the only place expected
to know concrete services, repositories, controllers, and runtime
configuration at the same time.

## Directories

### `lib/domain`

Framework-independent business values and entities. Put opaque identifiers,
validated scalar types, and core records here.

Allowed dependencies: OCaml standard library and small value-oriented
libraries such as `ptime`.

Must not depend on application services, ports, Dream, PostgreSQL, DTOs, or
support packages concerned with HTTP/OpenAPI.

### `lib/application`

Use cases, security policy, input structures, and service interfaces.
Application code coordinates domain values through ports and returns
`App_error` values.

Allowed dependencies: `lib/domain`, `lib/ports`, and general-purpose runtime
libraries such as Lwt.

Must not depend on Dream, PostgreSQL repositories, SQL-generated modules, or
web DTOs.

Application services own business failures such as not-found, forbidden, and
conflict. They wrap technical port failures as explicit dependency failures;
they do not convert business failures into HTTP statuses or response messages.

### `lib/ports`

Interfaces required by application services. A port describes what the
application needs, not how PostgreSQL or another adapter provides it.

Allowed dependencies: `lib/domain` and application-level error/value types.

Must not expose Caqti connections, SQL rows, Dream requests, or DTOs.

### `lib/infrastructure`

Concrete adapters for PostgreSQL, connection management, transactions,
sqlc-generated queries, token signing, and password hashing. Translate database
rows into domain values and driver failures into application errors at this
boundary. Cryptographic libraries and secrets also remain here, behind narrow
ports consumed by application services.

Allowed dependencies: domain, ports, application errors, Caqti, and generated
query/runtime packages.

Do not place business validation or HTTP response decisions here.

### `lib/web`

Dream-specific delivery code:

- `*_dto` owns wire types, codecs, schemas, and DTO conversions.
- `*_endpoint` assembles typed endpoint body descriptors.
- `*_controller` authenticates/parses request inputs and invokes services.
- `endpoint.ml` pairs `Api_contract.operation` metadata with a Dream handler.
- `realworld_http.ml` owns RealWorld HTTP authentication and error mapping.

DTOs must remain independent from Dream and `Endpoint`. See
[dto-convention.md](dto-convention.md) for the complete boundary convention.

Controllers translate application errors into the shared HTTP endpoint error
contract. Authentication-header failures, request decoding failures, status
codes, client-facing messages, and infrastructure-failure logging belong here.

### `support`

First-party, business-neutral packages that could be reused by another API:

- `api_contract`: framework-neutral HTTP operation metadata.
- `openapi_schema`: runtime constructors used by generated schemas.
- `openapi_document`: renders API contracts as OpenAPI documents.
- `ppx_openapi_schema`: compile-time schema derivation.
- `validation`: framework- and domain-neutral validation composition.

Support packages must not depend on `lib/web`, Dream, repositories, or business
domain modules. Runtime rendering does not belong in the PPX.

### `vendor`

Third-party source copied into this repository. Do not put project-owned
support libraries here. Avoid modifying vendored code except when maintaining
an intentional local patch.

### `bin`

Process entry points and dependency wiring. Construct implementations here;
keep reusable policy and request handling in their owning libraries.

### `db`

`schema.sql` is the sqlc schema snapshot, `queries.sql` defines generated query
inputs, and `migrations/` contains immutable runtime database changes.

### `test`

Fast tests live directly under `test/`. PostgreSQL and external contract flows
live under `test/integration/`. Shared fixtures should model domain inputs,
not expose repository implementation details unnecessarily.

## Where should new code go?

```text
Business value or invariant?             → lib/domain
Use case or business validation?          → lib/application
Interface needed by a use case?           → lib/ports
PostgreSQL/Caqti implementation?          → lib/infrastructure
JSON, Dream, routing, or HTTP behavior?    → lib/web
Reusable first-party technical package?   → support
Externally maintained copied source?       → vendor
Process construction or startup?           → bin
```

When a change appears to require an inward package to import an outward one,
introduce a narrow port or neutral data type instead of reversing the
dependency direction.

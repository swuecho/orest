# OCaml Todo and RealWorld APIs

This example implements the [Todo-Backend specification](https://www.todobackend.com/)
with OCaml 5, Dream, Lwt, PostgreSQL, sqlc-ocaml, Caqti 2.x, Argon2id,
Yojson, and Dune.

The API root is `http://localhost:8080/todos`; PostgreSQL is exposed on host
port 5439.

The server also implements the [RealWorld API specification](https://github.com/realworld-apps/realworld/tree/main/specs/api)
under `http://localhost:8080/api`, including JWT authentication, users,
profiles and follows, articles and feeds, comments, favorites, and tags.

See [docs/realworld-hurl.md](docs/realworld-hurl.md) for instructions on running
the official RealWorld Hurl specification tests locally.

See [docs/realworld-endpoint-pipeline.md](docs/realworld-endpoint-pipeline.md)
for an explanation of the controller combinators, partial application, and the
request flow through handlers such as login.

See [docs/endpoint-combinator-pattern.md](docs/endpoint-combinator-pattern.md)
for a concise architectural summary and guidance for applying the pattern to
new endpoints.

See [docs/type-indexed-endpoint-tutorial.md](docs/type-indexed-endpoint-tutorial.md)
for a step-by-step introduction to the endpoint GADT, normal builder usage,
its four type indices, existential request type, and common compiler errors.

See [docs/gadt-syntax-guide.md](docs/gadt-syntax-guide.md) for a focused guide
to GADT underscores, constructor signatures, type refinement, locally abstract
types, and the endpoint type slots.

See [docs/endpoint-gadt-comparison.md](docs/endpoint-gadt-comparison.md) for a
side-by-side comparison with the preserved non-GADT implementation and the trade-offs
between the two designs.

See [docs/advanced-ocaml-learning-path.md](docs/advanced-ocaml-learning-path.md)
for the complete advanced-language curriculum, covering inference, modules,
row types, GADTs, effects, concurrency, runtime behavior, and engineering tools.

See [docs/feature-slice-architecture.md](docs/feature-slice-architecture.md)
for the RealWorld feature boundaries, dependency rules, and extension guide.

See [docs/opaque-domain-types.md](docs/opaque-domain-types.md) for the opaque
identifier and validated-value pattern used across HTTP, application, domain,
and PostgreSQL boundaries.

See [docs/dto-convention.md](docs/dto-convention.md) for the canonical DTO,
endpoint-descriptor, validation, JSON codec, and OpenAPI component conventions.

See [docs/typescript-client.md](docs/typescript-client.md) for offline OpenAPI export and
generation of a typed Fetch client with Hey API.

See [docs/dependency-and-directory-guide.md](docs/dependency-and-directory-guide.md)
for package ownership, allowed dependencies, and where new code should live.

See [docs/ports-and-adapters.md](docs/ports-and-adapters.md) for how application
services consume port contracts, infrastructure implements them, and the
composition root connects the two.

See [docs/application-effect-plan.md](docs/application-effect-plan.md) for the
proposed incremental `Reader + Result + Lwt` application effect, its semantics,
pilot migrations, tests, and adoption criteria.

See [docs/scoped-resource-lifecycle.md](docs/scoped-resource-lifecycle.md) for
the acquire-use-release resource model, graceful server shutdown sequence, and
guidance for adding future process-lifetime resources.

See [docs/structured-error-model.md](docs/structured-error-model.md) for typed
infrastructure failure classification, database operation labels, constraint
mapping, diagnostic redaction, and HTTP status policy.

See [docs/first-class-modules.md](docs/first-class-modules.md) for a
beginner-oriented explanation of the first-class connection modules used by
Caqti and the database pool.

See [docs/typed-query-cardinality.md](docs/typed-query-cardinality.md) for how
sqlc `:one`, `:many`, and execution annotations become generated GADT tags that
database helpers enforce at compile time.

See [docs/typed-authentication-contexts.md](docs/typed-authentication-contexts.md)
for how endpoint authentication policy, handler context types, token handling,
and OpenAPI security metadata are kept in sync.

## Project layout

```text
bin/                         Application entry point and dependency wiring
lib/config/                  Environment-backed configuration
lib/domain/                  Framework-independent domain types
lib/application/             Use-case services, security, and input structures
lib/ports/                   Outbound interfaces required by application services
lib/infrastructure/          PostgreSQL adapter and sqlc-generated queries
support/api_contract/        Framework-neutral HTTP operation metadata
support/openapi_schema/      Runtime support for generated JSON Schemas
support/openapi_document/    OpenAPI renderer for API contracts
support/ppx_openapi_schema/  Compile-time JSON Schema derivation
support/validation/          Framework- and domain-neutral validation primitives
db/migrations/               Ordered, transactional SQL migrations
lib/web/                     Dream controllers, DTOs, HTTP helpers, middleware
db/                          PostgreSQL schema and source SQL queries
```

Dependencies point inward: the web and infrastructure layers depend on the
application and domain layers, while `bin/main.ml` assembles the application.
Application services receive clock, cryptographic randomness, and password
hashing through explicit runtime capabilities, so tests can replace them with
deterministic implementations.

## Configuration

The application recognizes these environment variables:

- `DATABASE_URL`
- `PUBLIC_TODOS_URL`
- `INTERFACE`
- `PORT`
- `CORS_ALLOW_ORIGIN`
- `JWT_SECRET` (set this to a strong secret outside local development)
- `MAX_JSON_BODY_BYTES` (defaults to 1048576 bytes)

## Local development

For a complete machine setup, including native packages, the CI-pinned
`sqlc-ocaml` runtime, OPAM dependencies, and troubleshooting, see
[docs/setup.md](docs/setup.md).

The `sqlc-ocaml` repository is expected to be a sibling directory containing
`bin/sqlc-gen-ocaml`:

```sh
sqlc generate
dune build
DATABASE_URL=postgresql://hwu@localhost:5432/hwu dune exec ./bin/main.exe
```

Apply pending versioned migrations to the configured database:

```sh
DATABASE_URL=postgresql://hwu@localhost:5432/hwu \
  migra migrate --dir db/migrations
```

`db/schema.sql` remains the schema snapshot consumed by sqlc. Runtime database
changes must be added as a new file under `db/migrations`; never edit a
migration after it has been applied because Migra validates stored checksums.

Alternatively, run the containerized development stack and smoke test:

```sh
docker compose up --build
./e2e.sh
```

Compose runs migrations to completion before starting the API.

## Database infrastructure

`Database` is the shared PostgreSQL runtime used by every adapter. It owns
pool creation and draining, connection checkout, transaction execution,
driver-error translation, and readiness validation. Repository modules should
use `Database.execute` for individual generated queries and
`Database.with_transaction` for workflows that share a connection, rather than
calling the sqlc runtime's pool API directly.

Each generated query descriptor carries the stable name declared in the SQL
source. `Database.execute database Queries.ListArticles.query params` uses that
name automatically. Caqti and PostgreSQL failures are classified as unavailable,
timeout, constraint violation, or unexpected; detailed diagnostics are logged
but never returned to API clients.

The composition root owns the database through `Scoped_resource`. SIGINT and
SIGTERM stop the Dream listener, wait for in-flight requests to finish, and
then drain the database pool. The same acquire-use-release convention should
be used for future process-lifetime resources.

The server exposes two operational endpoints:

- `GET /health/live` reports whether the process is serving requests.
- `GET /health/ready` validates a pooled database connection and returns 503
  when PostgreSQL is unavailable.

## API documentation

The server generates an OpenAPI 3.1 document from the same endpoint
descriptors used to construct its Dream routes. DTO JSON Schemas are generated
from their OCaml record definitions at compile time. Typed JSON endpoint
constructors keep each request decoder and response encoder coupled to the
schemas used in the generated document.

- `GET /openapi.json` returns the generated OpenAPI document.
- `GET /docs` serves the interactive Scalar API reference.

Todo, health, and RealWorld endpoints use the generated endpoint pipeline, so
the OpenAPI document describes every public API route, including request and
response schemas, parameters, authentication requirements, and error responses.

## Tests

Fast unit tests do not require PostgreSQL:

```sh
dune runtest
```

The database integration workflow verifies migration apply/rollback/reapply,
starts the real server, and runs the pinned official RealWorld Hurl contract
(13 files and 154 requests at the currently pinned revision):

```sh
createdb todobackend_test
DATABASE_URL=postgresql://localhost/todobackend_test \
  ./test/integration/migrations.sh
DATABASE_URL=postgresql://localhost/todobackend_test \
  ./test/integration/realworld.sh
```

Both scripts refuse database URLs whose database name does not contain `test`
or `integration`. GitHub Actions runs the same workflow against a PostgreSQL 17
service container.

Manual requests:

```sh
curl -X POST -H 'Content-Type: application/json' \
  -d '{"title":"buy milk","order":1}' http://localhost:8080/todos
curl http://localhost:8080/todos
```

To run the official browser suite, open:

```text
https://www.todobackend.com/specs/index.html?http://localhost:8080/todos
```

The implementation is verified against all 16 tests in that suite (16 passes,
0 failures).

Stop and remove the containers with:

```sh
docker compose down -v
```

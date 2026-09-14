# OCaml Todo and RealWorld APIs

This example implements the [Todo-Backend specification](https://www.todobackend.com/)
with OCaml 5, Dream, Lwt, PostgreSQL, sqlc-ocaml, Caqti 2.x, Argon2id,
Yojson, and Dune.

The API root is `http://localhost:8080/todos`; PostgreSQL is exposed on host
port 5439.

The server also implements the [RealWorld API specification](https://github.com/realworld-apps/realworld/tree/main/specs/api)
under `http://localhost:8080/api`, including JWT authentication, users,
profiles and follows, articles and feeds, comments, favorites, and tags.

## Documentation

Documentation is split by purpose so application guidance is not mixed with
the OCaml curriculum:

- [Product documentation](docs/product/README.md) covers setup, architecture,
  API conventions, database integration, testing, and operations.
- [OCaml curriculum](docs/learning/README.md) covers the language, type system,
  modules, GADTs, concurrency, runtime behavior, and engineering tools.
- [Documentation index](docs/README.md) explains where new documents belong.

## Project layout

```text
bin/                         Application entry point: configuration, signals, PostgreSQL
lib/app/                     Composition of ports, services, controllers, and middleware
lib/config/                  Environment-backed configuration
lib/domain/                  Framework-independent domain types
lib/application/             Use-case services, security, and input structures
lib/ports/                   Outbound interfaces required by application services
lib/infrastructure/          PostgreSQL adapter and sqlc-generated queries
support/app_kernel/          App_error and App_effect, shared by every layer
support/env_config/          Applicative environment-variable loading
support/dto_support/         Json_field and Timestamp wire types for DTOs
support/postgres_support/    Pool, typed queries, error classification (functor over sqlc)
support/jwt_support/         HS256 tokens
support/argon2_support/      Argon2id password hashing
support/api_contract/        Framework-neutral HTTP operation metadata
support/openapi_schema/      Runtime support for generated JSON Schemas
support/openapi_document/    OpenAPI renderer for API contracts
support/ppx_openapi_schema/  Compile-time JSON Schema derivation
support/validation/          Framework- and domain-neutral validation primitives
db/migrations/               Ordered, transactional SQL migrations
db/seed/                     Idempotent registry demo data (make seed-demo)
lib/web/framework/           orest_web: the reusable typed HTTP framework (see its README)
lib/web/{todo,realworld}/    Feature slices: controllers and DTOs built on orest_web
db/                          PostgreSQL schema and source SQL queries
docs/product/                Application setup, architecture, and operations
docs/learning/               OCaml language and engineering curriculum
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
- `CORS_ALLOW_METHODS` (comma-separated; defaults to the framework's methods)
- `CORS_ALLOW_HEADERS` (comma-separated; defaults to `Accept, Authorization,
  Content-Type, X-Request-Id`)
- `CORS_EXPOSE_HEADERS` (comma-separated; defaults to `X-Request-Id`)
- `CORS_ALLOW_CREDENTIALS` (defaults to true; ignored for a wildcard origin)
- `CORS_MAX_AGE_SECONDS` (defaults to 86400)
- `JWT_SECRET` (set this to a strong secret outside local development)
- `JWT_LIFETIME_SECONDS` (defaults to 604800, seven days)
- `MAX_JSON_BODY_BYTES` (defaults to 1048576 bytes)
- `SHUTDOWN_TIMEOUT_SECONDS` (defaults to 30; longest wait for in-flight
  requests before the database pool is released)

Invalid values for any of these are reported together at startup and the
process exits with status 2.

## Local development

For a complete machine setup, including native packages, the CI-pinned
`sqlc-ocaml` runtime, OPAM dependencies, and troubleshooting, see
[docs/product/setup.md](docs/product/setup.md).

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

### Everyday development commands

After installing the OPAM dependencies, run `make help` for the common tasks:

```sh
make dev            # Start PostgreSQL, migrate, and restart the API on edits
make doctor         # Diagnose tools, configuration, API port, and database access
make build          # Compile every target
make test           # All tests that do not require a running database
make test TEST=router_test # Run just the router suite
make test-watch TEST=router_test # Rerun that suite on edits
make test-watch     # Watch all tests
make test-framework # Only the reusable HTTP framework tests
make check          # Build, test, and check formatting; also used by CI
make client         # Regenerate openapi.json and the TypeScript API client
make format         # Apply formatting changes
make watch          # Rebuild on edits
make openapi        # Export openapi.json without starting the API
make seed-demo      # Load registry demo data (idempotent; safe to re-run)
```

Commands use the active OPAM switch. `make check` checks formatting without
rewriting source files. If an editor watcher already owns the default build
directory, use `make check BUILD_DIR=_build_check`. The generated TypeScript
client and `openapi.json` are not committed; `make doctor` and `make dev`
refresh them from the current contract, and `make client` does so on demand.
Run `make check-client` to regenerate and typecheck the client and build the UI.

`TEST` accepts an OCaml test filename without `.ml`, including framework suites
such as `endpoint_test`. Unknown names fail with the available choices. Focused
runs always execute the selected suite; all-test runs use Dune's test cache.
The test watcher uses `_build_test_watch` and stays active after failures. Stop
it with Ctrl-C. Override its directory with `BUILD_DIR` or `TEST_WATCH_BUILD_DIR`.

`make dev` requires Docker Compose and Migra
(`opam install migra`). It starts only the Compose database, then runs the API
locally at `http://localhost:8080/docs`. Ctrl-C stops the API; the database and
its data remain available. Run `docker compose stop db` to stop the database.
The development watcher uses `_build_dev`, independently of editor builds.

Use `PORT=8081 make dev` to change the API port; the default Todo public URL
follows it. To use an existing database, run `DATABASE_URL=... make dev`;
Docker is then skipped and pending migrations are applied to that database.
Explicit environment values take precedence; these commands do not load `.env`.
`make doctor` does not migrate data. An occupied API port is reported as a
failure, including when your development API is already running.

Tests can override a single repository operation through
`Harness.create ~configure_ports` and `Fake_ports.with_todos` (or the other
feature helpers). See [test fixtures](docs/product/test-fixtures.md) for examples.

Every library dependency must be declared directly in its Dune target. Feature
modules are namespaced under `Todo_backend_todo_web` and
`Todo_backend_realworld_web`; composition lives under `Todo_backend_app`.
See the [dependency guide](docs/product/dependency-and-directory-guide.md)
for the rules to follow when adding a feature or reusable framework module.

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

Every response carries an `X-Request-Id` header. A client-supplied id is
echoed when it is a short printable token; otherwise one is generated. Logged
infrastructure failures are prefixed with the same id.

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

A config, template, and prompt registry is available under
`/api/projects/{project}/entries`: named entries hold immutable, author-stamped
versions, a save only appends a version when the content changed, and free-form tags
such as `prod` or `staging` point at a version. The per-project tag catalogue lives at
`/api/projects/{project}/tags`. See the [registry plan](docs/product/registry-plan.md)
for the data model, save rule, and endpoint list. Run `make seed-demo` to load
idempotent [demo data](db/seed/README.md) for local use.

## Tests

Fast unit tests do not require PostgreSQL. They include an in-process router suite
(`test/router_test.ml`) that drives the complete application handler, built by the
same `App` composition the server uses, over in-memory port fakes from
`test/support/`. It covers routing, typed path parameters, authentication, error
rendering, CORS, and the configured body limit end to end:

```sh
dune runtest
```

The database integration workflow verifies migration apply/rollback/reapply,
starts the real server, runs the pinned official RealWorld Hurl contract
(13 files and 154 requests at the currently pinned revision), and checks that
the registry demo seed is complete and idempotent:

```sh
createdb todobackend_test
DATABASE_URL=postgresql://localhost/todobackend_test \
  ./test/integration/migrations.sh
DATABASE_URL=postgresql://localhost/todobackend_test \
  ./test/integration/realworld.sh
DATABASE_URL=postgresql://localhost/todobackend_test \
  ./test/integration/registry_seed.sh
```

All three scripts refuse database URLs whose database name does not contain
`test` or `integration`. GitHub Actions runs the same workflow against a PostgreSQL 17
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

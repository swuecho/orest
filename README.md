# Orest registry API

A config, template, and prompt registry built with OCaml 5, Dream, Lwt,
PostgreSQL, qb, Caqti 2.x, Argon2id, Yojson, and Dune. The HTTP layer is
`orest-web` (`orest_web`), a reusable typed-endpoint framework that
derives its OpenAPI document from the same endpoint descriptors used to build
the Dream routes.

The API root is `http://localhost:8080`; PostgreSQL is exposed on host port
5439. Accounts authenticate with a JSON Web Token issued by the account
endpoints, and every team-, project-, and registry-scoped operation is
authorized against that account.

## Documentation

Documentation is split by purpose so application guidance is not mixed with the
OCaml curriculum:

- [Your first API in 15 minutes](docs/product/first-api-in-15-minutes.md) runs the
  starter and adds a field, a query parameter and a test to it. Start here.
- [Product documentation](docs/product/README.md) covers setup, architecture,
  API conventions, database integration, testing, and operations.
- [OCaml curriculum](docs/learning/README.md) covers the language, type system,
  modules, GADTs, concurrency, runtime behavior, and engineering tools.
- [Documentation index](docs/README.md) explains where new documents belong.
- [AGENTS.md](AGENTS.md) is the contributor and agent contract: the invariants,
  commands, golden path, and the review workflow. Read it first.
- [Decision records](docs/decisions/README.md) capture a choice and the
alternatives it rejected.

Five artifacts are generated from the code and verified in `make check`, so they
cannot drift while you read them:

- `contract/routes.md` (in `orest-registry`), the endpoint index
  (`make routes` prints it with each operation linked to its source line).
- `contract/schemas.md` (in `orest-registry`), the component/field index
  (`make schemas` prints it with each component linked to its declaration).
- `contract/errors.md` (in `orest-registry`), every error code with its status and
  the constructors that produce it (`make errors`).
- [`docs/product/architecture-map.md`](docs/product/architecture-map.md), the
  library dependency map (`make architecture`).
- [`docs/product/module-map.md`](docs/product/module-map.md), the module reading
  map: one row per interface, with its first doc line (`make module-map`).

`make verify` runs everything CI enforces (`make check`, `make docs`, and the
client build). `make review` prints the semantic delta of the working tree; see
[AGENTS.md](AGENTS.md).

Run `make docs` for the browsable odoc API reference of the framework and
support libraries; odoc warnings are fatal, so a broken cross-reference fails
the build rather than the reader.

## Project layout

```text
orest-web/                   orest_web: the reusable typed HTTP framework (packaged as
                             orest-web; see its README)
orest-web/runtime/           orest_web_runtime: serving, middleware, probes, shutdown
orest-web/env/               orest_web_env: optional environment-backed server settings
orest-web/testing/           orest_web_testing: HTTP harness, assertions, conformance
bin/                         Application entry point: configuration, signals, PostgreSQL
starter/                     Template for a new API on PostgreSQL: orest-web + qb (see its README)
lib/app/                     Composition of ports, services, controllers, and middleware
lib/config/                  Environment-backed configuration
lib/domain/                  Framework-independent domain types
lib/application/             Use-case services, security, and input structures
lib/ports/                   Outbound interfaces required by application services
lib/infrastructure/          PostgreSQL adapters and qb-generated queries
support/app_kernel/          App_error and App_effect, shared by every layer
support/env_config/          Applicative environment-variable loading
support/dto_support/         Json_field and Timestamp wire types for DTOs
support/orest_qb/            orest-web-qb: the pool, qb statements, changesets, transactions, error classification
support/postgres_support/    Stored-value decoding and the [%stored_row] ppx
support/jwt_support/         HS256 tokens
support/argon2_support/      Argon2id password hashing
support/openapi/             Operation contract, JSON Schema builders and validator, OpenAPI renderer
support/ppx_openapi_schema/  Compile-time JSON Schema derivation
support/validation/          Framework- and domain-neutral validation primitives
db/migrations/               Ordered, transactional SQL migrations
db/seed/                     Idempotent registry demo data (make seed-demo)
lib/web/{account,workspace,registry}/  Feature slices: controllers and DTOs
db/                          PostgreSQL schema and source SQL queries
docs/product/                Application setup, architecture, and operations
docs/learning/               OCaml language and engineering curriculum
docs/decisions/              Dated decision records and the alternatives they rejected
AGENTS.md                    Contributor and agent contract: invariants, commands, review
```

Dependencies point inward: the web and infrastructure layers depend on the
application and domain layers, while `bin/main.ml` assembles the application.
Application services receive password hashing and token issuance through
explicit runtime capabilities, so tests can replace them with deterministic
implementations.

## Configuration

Every variable has a local development default. Invalid values for any of them
are reported together at startup and the process exits with status 2.

### Essential

Core settings for connecting to PostgreSQL, signing tokens, and binding the HTTP
server:

- `DATABASE_URL` (defaults to `postgresql://orest:orest@localhost:5439/orest`)
- `JWT_SECRET` (set this to a strong secret of at least 16 characters outside
  local development)
- `PUBLIC_API_URL` (defaults to `http://localhost:8080`)
- `INTERFACE` (defaults to `0.0.0.0`)
- `PORT` (defaults to `8080`)

### Production and tuning

Sensible defaults work out of the box; adjust these when deploying behind a
reverse proxy or tuning limits and timeouts:

- `TRUSTED_PROXIES` (comma-separated IP addresses; empty by default. Set it to
  the address of the reverse proxy in front of the API, such as `127.0.0.1` for
  the Caddy deployment, so the rate limiter reads the client from
  `X-Forwarded-For` instead of seeing every request as the proxy's)
- `SECURITY_HEADERS` (defaults to `true`; set to `false` to omit the response
  security headers, for example when an edge proxy sets them)
- `JWT_LIFETIME_SECONDS` (defaults to `604800`, seven days)
- `MAX_JSON_BODY_BYTES` (defaults to `1048576` bytes)
- `REQUEST_TIMEOUT_SECONDS` (unset by default; a positive value sets a
  per-request deadline. A request that outlives it is cancelled and answered
  as a retryable timeout, and database queries run under the remaining budget)
- `DATABASE_STATEMENT_TIMEOUT_MS` (defaults to `0`, no timeout; a positive value
  sets PostgreSQL `statement_timeout` on every pooled connection, so a statement
  that runs longer is aborted and answered as a retryable timeout)
- `SHUTDOWN_TIMEOUT_SECONDS` (defaults to `30`; longest wait for in-flight
  requests before the database pool is released)

### Add-ons

Optional features you only need to configure when enabling browser cross-origin
access or OpenTelemetry export:

#### CORS

- `CORS_ALLOW_ORIGIN` (defaults to `*`)
- `CORS_ALLOW_METHODS` (comma-separated; defaults to the framework's methods)
- `CORS_ALLOW_HEADERS` (comma-separated; defaults to `Accept, Authorization,
  Content-Type, X-Request-Id`)
- `CORS_EXPOSE_HEADERS` (comma-separated; defaults to `X-Request-Id,
  X-Trace-Id`)
- `CORS_ALLOW_CREDENTIALS` (defaults to `true`; ignored for a wildcard origin)
- `CORS_MAX_AGE_SECONDS` (defaults to `86400`)

#### OpenTelemetry

- `OTEL_EXPORTER_OTLP_ENDPOINT` (unset by default; an OpenTelemetry collector
  base URL. When set, spans are exported as OTLP/HTTP to
  `<endpoint>/v1/traces`)
- `OTEL_SERVICE_NAME` (defaults to `orest`; the OTLP `service.name` resource
  attribute)

## Security

- Passwords are hashed with Argon2id (`m_cost` 64 MiB, `t_cost` 3). Because hashing
  is deliberately expensive, `POST /api/users` (registration) and
  `POST /api/users/login` are rate-limited by client address (ten attempts per
  minute); the limiter answers `429` with a `Retry-After` header before the
  password is hashed. Behind a reverse proxy, list the proxy in
  `TRUSTED_PROXIES`, or every client shares the proxy's single allowance.
- Every response carries HSTS, `X-Content-Type-Options: nosniff`, a referrer
  policy, `X-Frame-Options: DENY`, and `Content-Security-Policy: frame-ancestors
  'none'`. Set `SECURITY_HEADERS=false` when these are set at the edge.
- Tokens are HS256 JWTs; set a strong `JWT_SECRET` outside development. API keys
  are stored as hashes and can be revoked.
- CORS and the JSON body limit are configurable; see the variables above.
- A caller's W3C `traceparent` is continued and propagated on outbound calls, so a
  request is one trace across services.

## Local development

For a complete machine setup, including native packages, the pinned qb
packages, OPAM dependencies, and troubleshooting, see
[docs/product/setup.md](docs/product/setup.md).

```sh
dune build
DATABASE_URL=postgresql://hwu@localhost:5432/hwu dune exec ./bin/main.exe
```

Apply pending versioned migrations to the configured database:

```sh
DATABASE_URL=postgresql://hwu@localhost:5432/hwu \
  qb-migrate up -m db/migrations
```

The migrations are also the schema the queries in `db/queries/` are typed from (see
[typed queries](docs/product/typed-queries.md)). Database changes must be added as a
new file under `db/migrations`; never edit a migration after it has been applied
because qb-migrate checks the text of every applied file. A database migrated by migra
before the switch to qb is adopted once with `scripts/adopt_migra_database.sh`.

Alternatively, build and run the API in a self-contained static container via
the `api` Compose profile; the default `docker compose up` starts only the
database and the observability stack:

```sh
docker compose --profile api up --build
```

With the profile, Compose runs migrations to completion before starting the API.

### Everyday development commands

After installing the OPAM dependencies, run `make help` for the common tasks:

```sh
make dev            # Start PostgreSQL, migrate, and restart the API on edits
make doctor         # Diagnose tools, configuration, API port, and database access
make build          # Compile every target
make test           # All tests that do not require a running database
make test TEST=registry_test # Run just the registry suite
make test-watch TEST=account_test # Rerun that suite on edits
make test-watch     # Watch all tests
make test-framework # Only the reusable HTTP framework tests
make check          # Build, test, and check formatting; also used by CI
make client         # Regenerate openapi.json and the TypeScript API client
make client-watch   # Regenerate the TypeScript client as the API contract changes
make mock           # Serve the contract as a mock on :8080, without a database
make format         # Apply formatting changes
make fix            # Apply formatting and regenerate the architecture and module maps
make watch          # Rebuild on edits
make openapi        # Export openapi.json without starting the API
make seed-demo      # Load registry demo data (idempotent; safe to re-run)
```

Commands use the active OPAM switch. `make check` checks formatting without
rewriting source files. If an editor watcher already owns the default build
directory, use `make check BUILD_DIR=_build_check`. The generated TypeScript
client and `openapi.json` are not committed; `make doctor` and `make dev`
refresh them from the current contract, and `make client` does so on demand.
`make dev-ui` additionally watches the running API's `/openapi.json` and
regenerates the client on every contract change, so no manual `make client` is
needed while Vite is running; `make client-watch` provides the same watcher for
a separately started UI. Run `make check-client` to regenerate and typecheck the
client and build the UI. `make mock` serves an example of every documented
operation on the same `:8080` without a database, for developing a consumer
against the contract.

`TEST` accepts an OCaml test filename without `.ml`, including framework suites
such as `endpoint_test`. Unknown names fail with the available choices. Focused
runs always execute the selected suite; all-test runs use Dune's test cache.
The test watcher uses `_build_test_watch` and stays active after failures. Stop
it with Ctrl-C. Override its directory with `BUILD_DIR` or `TEST_WATCH_BUILD_DIR`.

`make dev` requires Docker Compose and `qb-migrate`
(installed by `opam install . --deps-only --with-test --with-dev-setup`). It starts only
the Compose database, then runs the API
locally at `http://localhost:8080/docs`. Ctrl-C stops the API; the database and
its data remain available. Run `docker compose stop db` to stop the database.
The development watcher uses `_build_dev`, independently of editor builds.

Use `PORT=8081 make dev` to change the API port. To use an existing database,
run `DATABASE_URL=... make dev`; Docker is then skipped and pending migrations
are applied to that database. Explicit environment values take precedence;
these commands do not load `.env`. `make doctor` does not migrate data. An
occupied API port is reported as a failure, including when your development API
is already running.

Tests run against PostgreSQL, so start it first with `docker compose up -d db` (or
point `DATABASE_URL` at a server where you may create databases). A test can replace a
single repository operation through `Harness.create ~configure_ports`. See
[test fixtures](docs/product/test-fixtures.md) for examples.

Every library dependency must be declared directly in its Dune target. Feature
modules are namespaced under `Orest_account_web`,
`Orest_workspace_web`, and `Orest_registry_web`; composition lives
under `Orest_app`. See the
[dependency guide](docs/product/dependency-and-directory-guide.md) for the
rules to follow when adding a feature or reusable framework module.

## Database infrastructure

`Database` is the shared PostgreSQL runtime used by every adapter. It owns
pool creation and draining, connection checkout, transaction execution,
driver-error translation, and readiness validation. Repository modules should
use `Database.execute_one`, `execute_first`, `execute_list` and `execute` for
individual generated statements and `Database.with_transaction` for workflows that
share a connection, rather than using a Caqti pool directly.

Each generated statement carries the name declared in the SQL source.
`Database.execute_first database (Queries.get_registry_entry ~id)` reports that name
in its span and errors. Caqti and PostgreSQL failures are classified as
unavailable, timeout, constraint violation, or unexpected; detailed diagnostics
are logged but never returned to API clients.

The composition root owns the database through `Scoped_resource`. SIGINT and
SIGTERM stop the Dream listener, wait for in-flight requests to finish, and
then drain the database pool.

The server exposes two operational endpoints:

- `GET /health/live` reports whether the process is serving requests.
- `GET /health/ready` validates a pooled database connection and returns 503
  when PostgreSQL is unavailable.

Every response carries an `X-Request-Id` header. A client-supplied id is
echoed when it is a short printable token; otherwise one is generated. Logged
infrastructure failures are prefixed with the same id.

Every response also carries an `X-Trace-Id` header, the id of the request's
server span when telemetry is enabled. The access log line carries both the
request id and the trace id, so a log, a response, and a trace in the backend
can be correlated.

## API documentation

The server generates an OpenAPI 3.1 document from the same endpoint
descriptors used to construct its Dream routes. DTO JSON Schemas are generated
from their OCaml record definitions at compile time.

- `GET /openapi.json` returns the generated OpenAPI document.
- `GET /docs` serves the interactive Scalar API reference.

Account, workspace, health, and registry endpoints all use the generated
endpoint pipeline, so the OpenAPI document describes every public route,
including request and response schemas, parameters, authentication
requirements, and error responses.

Accounts register and log in with `POST /api/users` and `POST /api/users/login`;
`GET` and `PUT /api/user` read and update the current account. Teams and
projects live under `/api/teams` and `/api/projects`, with membership and a
per-project tag catalogue. A config, template, and prompt registry is available
under `/api/projects/{project}/entries`: named entries hold immutable,
author-stamped versions, a save only appends a version when the content changed,
and free-form tags such as `prod` or `staging` point at a version. See the
[registry plan](docs/history/registry-plan.md) for the data model, save rule,
and endpoint list. Run `make seed-demo` to load idempotent
demo data (`db/seed/README.md` in `orest-registry`) for local use.

## Tests

The application tests need PostgreSQL (`docker compose up -d db`). They include an
in-process account suite (`test/account_test.ml`) and registry suite
(`test/registry_test.ml`) that drive the complete application handler, built by the
same `App` composition the server uses, over the real PostgreSQL adapters on a
database the harness builds from the migrations for each test process. They cover routing,
typed path parameters, authentication, error rendering, CORS, and the
configured body limit end to end:

```sh
dune runtest
```

The database integration workflow verifies migration apply/rollback/reapply and
checks that the registry demo seed is complete and idempotent:

```sh
createdb orest_test
DATABASE_URL=postgresql://localhost/orest_test \
  ./test/integration/migrations.sh
DATABASE_URL=postgresql://localhost/orest_test \
  ./test/integration/registry_seed.sh
```

Both scripts refuse database URLs whose database name does not contain `test`
or `integration`. GitHub Actions runs the same workflow against a PostgreSQL 17
service container.

Manual requests:

```sh
curl -X POST -H 'Content-Type: application/json' \
  -d '{"user":{"username":"alice","email":"alice@example.com","password":"password123"}}' \
  http://localhost:8080/api/users
```

Stop and remove the containers with:

```sh
docker compose down -v
```

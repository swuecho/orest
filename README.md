# OCaml Todo and RealWorld APIs

This example implements the [Todo-Backend specification](https://www.todobackend.com/)
with OCaml 5, Dream, Lwt, PostgreSQL, sqlc-ocaml, Caqti 2.x, Yojson, and Dune.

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

See [docs/feature-slice-architecture.md](docs/feature-slice-architecture.md)
for the RealWorld feature boundaries, dependency rules, and extension guide.

See [docs/opaque-domain-types.md](docs/opaque-domain-types.md) for the opaque
identifier and validated-value pattern used across HTTP, application, domain,
and PostgreSQL boundaries.

## Project layout

```text
bin/                         Application entry point and dependency wiring
lib/config/                  Environment-backed configuration
lib/domain/                  Framework-independent domain types
lib/application/             Services, errors, and repository contracts
lib/infrastructure/          PostgreSQL adapter and sqlc-generated queries
lib/web/                     Dream controllers, DTOs, HTTP helpers, middleware
db/                          PostgreSQL schema and source SQL queries
```

Dependencies point inward: the web and infrastructure layers depend on the
application and domain layers, while `bin/main.ml` assembles the application.

## Configuration

The application recognizes these environment variables:

- `DATABASE_URL`
- `PUBLIC_TODOS_URL`
- `INTERFACE`
- `PORT`
- `CORS_ALLOW_ORIGIN`
- `JWT_SECRET` (set this to a strong secret outside local development)

## Local development

The `sqlc-ocaml` repository is expected to be a sibling directory containing
`bin/sqlc-gen-ocaml`:

```sh
sqlc generate
dune build
DATABASE_URL=postgresql://hwu@localhost:5432/hwu dune exec ./bin/main.exe
```

Initialize the schema in the local Homebrew PostgreSQL database once:

```sh
psql "postgresql://hwu@localhost:5432/hwu" -f db/schema.sql
```

Alternatively, run the containerized development stack and smoke test:

```sh
docker compose up --build
./e2e.sh
```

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

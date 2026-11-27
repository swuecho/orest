# Starter: a notes API on PostgreSQL

The application template to copy when starting a new API with a database: orest-web
endpoints, [qb](https://github.com/swuecho/qb) for the table, queries, changesets and
migrations, and `orest-web-qb` joining the two.

```
db/migrations/001_notes.sql  the schema, applied by qb-migrate
src/notes.ml                 the feature: a qb table, DTOs, changesets, five endpoints
bin/main.ml                  the composition root: connect, build the endpoints, serve
test/notes_test.ml           the same handler driven in process, on a database of its own
```

It shows one of each thing an API on a database needs:

- a qb table, read with the query builder (`from … |> where … |> Qb_lwt.first`);
- writes as changesets: typed changes, rules checked before anything is sent, and a
  unique constraint the database enforces, both answered `422` with the field named;
- `Orest_qb.Database` for the pool, `Db` spans, the request deadline and errors;
- an update through `update_changeset`, and `404` for a row that is not there;
- bearer authentication for writes, and a derived OpenAPI document.

For a feature with many queries, keep them in `.sql` files and generate their types
with `qb-pg-parse queries`, as the main application does
([typed queries](../docs/product/typed-queries.md)).

## Run it here

[Your first API in 15 minutes](../docs/product/first-api-in-15-minutes.md) walks
through running it and adding a field, a query parameter and a test.

With the repository's database running (`docker compose up -d db`):

```sh
export DATABASE_URL=postgresql://orest:orest@localhost:5439/orest
qb-migrate up -m starter/db/migrations
opam exec -- dune exec ./starter/bin/main.exe
curl -X POST localhost:8080/notes -H 'Authorization: Bearer dev-token' \
  -H 'Content-Type: application/json' -d '{"title":"hello","body":"world"}'
curl localhost:8080/notes
open http://localhost:8080/docs
```

`NOTES_TOKEN` sets the write token (default `dev-token`) and `PORT` the port (default
`8080`). The test creates its own database on the server `DATABASE_URL` names and
drops it afterwards; it runs with `dune test starter` and with `make check`.

## Copy it into a new project

orest-web and qb are not on opam yet, so pin them:

```sh
opam pin add orest-web https://github.com/swuecho/orest.git
opam pin add orest-web-qb https://github.com/swuecho/orest.git
for package in qb qb-lwt qb-migrate; do
  opam pin add "$package" https://github.com/swuecho/qb.git
done
```

`qb-migrate` needs libpg_query (`brew install libpg_query`). Copy the four directories,
add a `dune-project` containing `(lang dune 3.12)`, fix the migrations path in
`test/dune`, and rename `starter_app` and `Notes` to your own feature.

The in-memory [framework starter](../orest-web/examples/starter/README.md) is the same
API without a database, for learning orest-web on its own.

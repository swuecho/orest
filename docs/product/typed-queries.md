# Typed queries with qb

The SQL the repositories run is written in `db/queries/*.sql`, one file per repository
(`accounts.sql`, `api_keys.sql`, `entries.sql`, `workspaces.sql`).
[`qb-pg-parse queries`](https://github.com/swuecho/qb) reads them, checks each one
against the schema the migrations in `db/migrations/` build, and writes
`lib/infrastructure/queries.ml`: one typed function per query. The adapters run those
statements through `Database` (`Orest_qb.Database`, the `orest-web-qb` package).

## A query

```sql
-- name: find_app_user_by_email
SELECT id, email, username, password_hash, bio, image
FROM app_users WHERE email = :email;
```

becomes

```ocaml
val find_app_user_by_email : email:string -> create_app_user_row Qb.stmt
```

and a repository runs it with the helper for the rows it expects:

```ocaml
Database.execute_first database
  (Queries.find_app_user_by_email ~email:(Email.to_string email))
  ~decode:decode_login_row
```

| Helper | Rows |
| --- | --- |
| `Database.execute` | none (`unit Qb.stmt`) |
| `Database.execute_one` | exactly one, decoded |
| `Database.execute_first` | the first, decoded, or `None` |
| `Database.execute_list` | all, decoded in order |
| `Database.fetch_all` | all, undecoded |

Inside `Database.with_transaction`, chain statements on the scope's connection with
`Qb_lwt.fetch_one`, `Qb_lwt.fetch_all` and `Qb_lwt.execute`.

Each statement is named after its `-- name:` line; that name is the `db <name>` span
and the operation of any error it fails with.

## Writing a query

- **Parameters** are `:name`, a labelled argument of the generated function. A name
  used twice is one argument. A parameter bound to a nullable column is written
  `:name?` and takes an `option`; `COALESCE(:email?, email)` keeps a column when the
  argument is `None`.
- **Types** come from the columns: `BIGINT` is `int64` (the generator runs with
  `--bigint int64`, since every id in the domain is `int64`), `INTEGER` is `int`,
  `TEXT` and `JSONB` are `string`, `TIMESTAMPTZ` is `Ptime.t`. Where nothing says a
  parameter's type (a bare `CASE WHEN :set_bio`), add a cast: `:set_bio::boolean`.
- **Rows** are a record `<query>_row` with a field per column, or the bare value for
  one column. Queries returning the same columns, with the same names and types, share
  the first one's record, so one decoder serves them all (`create_app_user_row` is the
  row of every query that reads a whole user).
- **Subqueries, `WITH` and `UNION`** are not typed by `qb-pg-parse`. The three queries
  that need them are written in `lib/infrastructure/queries_by_hand.ml` with
  `Qb.Stmt.make`, their types given by hand and their rows `Queries`' own records.
  Their SQL is checked by the integration tests rather than at build time, so keep
  that file short.

## Regenerating

`queries.ml` is committed, so building needs neither `qb-pg-parse` nor libpg_query. On
a machine that has `qb-pg-parse`:

```sh
make generate-queries      # regenerate and promote lib/infrastructure/queries.ml
```

`dune test` (and so `make check`) regenerates it and fails with the difference while
the committed copy is stale. Do not edit `queries.ml` by hand; it is listed in
`.ocamlformat-ignore` because the generator's layout is not `ocamlformat`'s.

`qb-pg-parse` needs [libpg_query](https://github.com/pganalyze/libpg_query), Postgres's
own parser: `brew install libpg_query`, or build it from source (CI does; see
`.github/workflows/ci.yml`).

## Migrations

`qb-migrate` applies the same `db/migrations/*.sql` files, in name order, each in a
transaction, and records them in `qb_migrations`. Migrations only go forward: to undo
one, add another. `qb-migrate up` also compares the database with the schema the
queries were typed from and reports any difference.

```sh
qb-migrate up -m db/migrations       # apply what is pending, then verify
qb-migrate status -m db/migrations
```

A database migrated by migra, before this project used qb, is adopted once with
`scripts/adopt_migra_database.sh` (see [the decision](../decisions/0007-qb-replaces-sqlc.md)).

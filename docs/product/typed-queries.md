# Typed queries with qb

[`qb`](https://github.com/swuecho/qb) is the typed query layer the `orest-web-qb`
package (`Orest_qb`) runs on PostgreSQL. A query is a `'row Qb.stmt`: its type says
what one row is, not how many come back. `Orest_qb.Database` runs a statement on the
pool and returns an `App_effect.t`, so a database failure arrives as an `App_error.t`
the endpoint's error policy already knows how to answer. See
[the decision](../decisions/0007-qb-replaces-sqlc.md) for why qb replaced sqlc.

## A table

The [PostgreSQL starter](../../starter/src/notes.ml) declares its table as a record
and one column per field, matching `starter/db/migrations/001_notes.sql`:

```ocaml
module Table = struct
  type t = { id : int; title : string; body : string; created_at : Ptime.t }

  let id = Qb.column "id" Qb.int (fun n -> n.id) ~primary_key:true ~auto_increment:true
  let title = Qb.column "title" Qb.text (fun n -> n.title)
  (* ... *)
end
```

Keep the module in step with the migrations by hand, or generate it with
`qb-pg-parse gen`.

## Running a query

A builder query runs on one pooled connection through `Database.run`, which names the
operation for telemetry and error messages:

```ocaml
Database.run ~operation:"find_note" database (fun db ->
    Qb.(from Table.table |> where Ops.(Table.id = id) |> Qb_lwt.first db))
```

A prepared `'row Qb.stmt` (for example one generated from SQL by
`qb-pg-parse queries`) runs with the helper for the rows it expects:

| Helper | Rows |
| --- | --- |
| `Database.execute` | none (`unit Qb.stmt`) |
| `Database.execute_one` | exactly one, decoded |
| `Database.execute_first` | the first, decoded, or `None` |
| `Database.execute_list` | all, decoded in order |
| `Database.fetch_all` | all, undecoded |

The decoding helpers are described in
[database query and row-decoding combinators](database-decoding-combinators.md).
Inside `Database.with_transaction`, chain statements on the scope's connection with
`Qb_lwt.fetch_one`, `Qb_lwt.fetch_all` and `Qb_lwt.execute`.

## Writes

A write is a changeset: the typed changes, the rules they must follow, and the
constraints the database may refuse them with. `Database.insert_changeset` and
`Database.update_changeset` run it, and an error of either kind fails with
`App_error.Invalid_input`, one error per field, which the error policy answers `422`:

```ocaml
Qb.Changeset.for_insert Table.table
|> changes input |> validated
|> Database.insert_changeset ~operation:"create_note" database
```

## Migrations

`qb-migrate` applies `db/migrations/*.sql`, in name order, each in a transaction, and
records them in `qb_migrations`. Migrations only go forward: to undo one, add another.
`qb-migrate up` also compares the database with the migrations and reports any
difference.

```sh
qb-migrate up -m starter/db/migrations       # apply what is pending, then verify
qb-migrate status -m starter/db/migrations
```

`qb` is not on opam yet; [setup](setup.md) shows how to pin it.

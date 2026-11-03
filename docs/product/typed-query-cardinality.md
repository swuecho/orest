# Typed sqlc query cardinality

This project preserves the cardinality declared in each sqlc query as part of
the generated OCaml type. The database API can therefore reject incompatible
query helpers at compile time instead of relying on naming conventions or
documentation.

For example, this SQL declaration:

```sql
-- name: CreateAppUser :one
INSERT INTO app_users (...) VALUES (...)
RETURNING ...;
```

generates a descriptor whose type contains `Queries.one`:

```ocaml
val query : (params, row, one) query
```

Meanwhile, a list declaration:

```sql
-- name: ListComments :many
SELECT ... FROM comments ...;
```

generates:

```ocaml
val query : (params, row list, many) query
```

The difference is visible to the type checker even though both values are
called `query` in their respective generated modules.

## Annotation mapping

The generator maps sqlc commands as follows:

| sqlc annotation | Generated result | Cardinality tag | Constructor |
| --- | --- | --- | --- |
| `:one` | `row` | `Queries.one` | `Queries.One` |
| `:many` | `row list` | `Queries.many` | `Queries.Many` |
| `:exec` | `unit` | `Queries.exec` | `Queries.Exec` |
| `:execrows` | affected-row count | `Queries.exec_rows` | `Queries.Exec_rows` |

These tags have no runtime data. Their purpose is to carry information from
the SQL declaration into OCaml type checking.

## The generated GADT

At the top of `Queries`, the generator emits abstract cardinality tags and a
generalized algebraic data type (GADT):

```ocaml
type one
type many
type exec
type exec_rows

type ('params, 'result, 'cardinality) query =
  | One :
      (string *
       (Database.connection ->
        'params ->
        ('result, Caqti_error.t) result Lwt.t)) ->
      ('params, 'result, one) query
  | Many :
      (string *
       (Database.connection ->
        'params ->
        ('result, Caqti_error.t) result Lwt.t)) ->
      ('params, 'result, many) query
  | Exec : ... -> ('params, 'result, exec) query
  | Exec_rows : ... -> ('params, 'result, exec_rows) query
```

The real generated definition spells the connection as a first-class
`Caqti_lwt.CONNECTION` module; `Database.connection` above is only shorthand
for readability.

The three type parameters represent:

1. `'params`: the record accepted by the generated query;
2. `'result`: the raw result returned by the generated query;
3. `'cardinality`: evidence of the original sqlc annotation.

The important property of a GADT constructor is that it fixes the third type
parameter. `One (...)` can only produce a value tagged `one`; `Many (...)` can
only produce a value tagged `many`. The generator selects that constructor
from the sqlc annotation, so repositories do not repeat the cardinality by
hand.

## How `Database.execute` uses the descriptor

`Database.execute` accepts every cardinality:

```ocaml
val execute :
  Database.t ->
  ('params, 'result, 'cardinality) Queries.query ->
  'params ->
  ('result, App_error.t) result Lwt.t
```

Its implementation opens the GADT, extracts the operation name and generated
execution function, checks out a pooled connection, and maps Caqti failures to
`App_error.t`:

```ocaml
let execute : type params output cardinality.
    t ->
    (params, output, cardinality) Queries.query ->
    params ->
    (output, App_error.t) result Lwt.t =
 fun database query params ->
  match query with
  | Queries.One (operation, execute)
  | Queries.Many (operation, execute)
  | Queries.Exec (operation, execute)
  | Queries.Exec_rows (operation, execute) ->
      with_connection ~operation database (fun connection ->
        execute connection params)
```

The `type params output cardinality.` syntax introduces locally abstract types.
This lets pattern matching refine the GADT index while guaranteeing that the
function returns the same indexed `'output` promised by its input descriptor.

## Cardinality-specific decoding helpers

The more specialized helpers constrain the phantom tag in their signatures.

`execute_one` accepts only `:one`:

```ocaml
val execute_one :
  Database.t ->
  ('params, 'row, Queries.one) Queries.query ->
  'params ->
  decode:('row -> ('value, App_error.t) result) ->
  ('value, App_error.t) result Lwt.t
```

`execute_first` and `execute_list` accept only `:many`:

```ocaml
val execute_first :
  Database.t ->
  ('params, 'row list, Queries.many) Queries.query ->
  'params ->
  decode:('row -> ('value, App_error.t) result) ->
  ('value option, App_error.t) result Lwt.t

val execute_list :
  Database.t ->
  ('params, 'row list, Queries.many) Queries.query ->
  'params ->
  decode:('row -> ('value, App_error.t) result) ->
  ('value list, App_error.t) result Lwt.t
```

Consequently, this is valid:

```ocaml
Database.execute_one database Queries.CreateAppUser.query params
  ~decode:decode_user_row
```

But this is rejected by the compiler:

```ocaml
Database.execute_one database Queries.ListComments.query params
  ~decode:decode_comment_row
```

The second expression supplies a `Queries.many` descriptor where
`Queries.one` is required. No query runs, and no runtime cardinality check is
needed; the program cannot compile.

## What `:many` does and does not mean

sqlc's `:many` means that the generated query returns a list. It does not say
whether application logic expects zero, one, or several meaningful rows.

This project deliberately keeps two policies for `:many` queries:

- `Database.execute_list` decodes every row;
- `Database.execute_first` returns `None` for an empty list and decodes only
  the first row.

Use `execute_first` only when a primary key, unique constraint, or equivalent
SQL condition guarantees that at most one row is meaningful. Extra rows are
ignored by that helper. The cardinality tag prevents confusing `:one` with
`:many`, but it cannot prove a uniqueness property that is absent from SQL.

## Transactions and direct execution

Inside a transaction, repositories currently call the generated
`Queries.<Name>.execute` function directly because the transaction already
owns a connection:

```ocaml
Database.with_transaction ~operation database (fun connection ->
  Queries.CreateArticle.execute connection params)
```

The generated `execute` function still has the raw cardinality-derived return
type (`row`, `row list`, or `unit`). The GADT descriptor is primarily used by
the pooled `Database.execute*` helpers; it does not add runtime state to a
transaction.

## Adding or changing a query

1. Choose the correct annotation in the query's file in `db/queries/`.
2. Run `sqlc generate`.
3. Use the generated `Queries.<Name>.query` descriptor with the matching
   database helper.
4. Compile and run the tests.

Do not edit the generated `queries*.ml` or `queries*.mli` files manually. The cardinality constructor
and signature are emitted by `sqlc-gen-ocaml`. Changing an annotation and
regenerating changes the descriptor type, so incompatible repository code is
identified during compilation.

## Why encode this in types?

Before typed descriptors, a query was represented only as an operation name
paired with an execution function. Its return type distinguished a row from a
row list, but the sqlc annotation itself was discarded. Helper compatibility
was therefore implicit in function shapes and documentation.

The GADT retains the source-level contract explicitly. This gives the codebase:

- a single source of truth in `db/queries/`;
- generated evidence instead of handwritten cardinality labels;
- clearer database-helper signatures;
- compile-time rejection of incompatible helpers;
- no additional database calls or runtime branching beyond opening the
  descriptor.

The pattern is useful because it makes an invalid architectural combination
unrepresentable while leaving normal repository call sites concise.

# Database query and row-decoding combinators

The infrastructure layer treats data read from PostgreSQL as untrusted input.
Constraints protect many invariants, but stored strings can still be invalid
for the current domain model after a deployment, manual repair, legacy import,
or application bug. A repository must therefore:

1. execute SQL and translate driver failures into `App_error.t`;
2. decode stored row values into domain types and report invalid persisted data
   as an infrastructure failure.

`Database.execute_one`, `Database.execute_first`, and `Database.execute_list`
combine those routine steps without moving domain-specific decoding into the
database module.

The examples name statements from a hypothetical generated `Queries` module (one
function per SQL query, as `qb-pg-parse queries` writes) and domain parsers such as
`Slug.parse`; none of them is part of this repository.

A statement is a `'row Qb.stmt`: its type says what one row is, not how
many there are. The helper a repository calls is the cardinality: `execute_one`
fails unless exactly one row comes back, `execute_first` reads the first or none, and
`execute_list` all of them. See [typed queries](typed-queries.md) for how statements
are generated.

## Responsibilities and type flow

```text
'row Qb.stmt
  -> run on a pooled connection: raw rows or Caqti_error.t
Postgres_error.to_app_error
  -> raw rows or App_error.t
decode : 'row -> ('value, App_error.t) result
  -> domain values or App_error.t
Repository
  -> result expressed in domain types
```

The combinators compose those boundaries:

```text
Database.execute_one   = fetch rows + require exactly one + decode it
Database.execute_first = fetch rows + decode the first, if any
Database.execute_list  = fetch rows + decode each in order
```

They do not know which fields exist or how a domain value is built. That stays
in a named repository decoder such as `decode_article_row`.

## `execute_one`

Use `execute_one` when the generated query contract returns exactly one row and
that row requires fallible persistence decoding:

```ocaml
Database.execute_one database
  (Queries.create_user ~email ~username)
  ~decode:(decode_user_row ~operation:"create_user")
```

There is no `option` in its result: no row, or more than one, is a failure. Query
errors are mapped before decoding, and decoder errors are returned unchanged. If
conversion is infallible, prefer `Database.fetch_all` rather than wrapping a total
mapping in `Ok` solely to use this helper.

## `execute_first`

Use `execute_first` for a generated query returning a row list when only its
first row is meaningful:

```ocaml
Database.execute_first database
  (Queries.get_article ~slug:(Slug.to_string slug))
  ~decode:(decode_article_row ~operation:"get_article")
```

Its outcomes are:

```text
query fails                 -> Error mapped database failure
query returns []            -> Ok None
first row decodes           -> Ok (Some value)
first row fails to decode   -> Error decoding infrastructure failure
query returns extra rows    -> extra rows are ignored
```

Ignoring extra rows is intentional, but creates a precondition: use this helper
only when SQL uniqueness, a primary key, or the query contract ensures at most
one row is meaningful. It is not a substitute for cardinality checking where
duplicates would themselves indicate corruption. Choosing only the first row is an
explicit repository policy, visible at the call site.

## `execute_list`

Use `execute_list` when every returned row must become a domain value:

```ocaml
Database.execute_list database
  (Queries.list_comments ~slug:(Slug.to_string slug))
  ~decode:(decode_comment_row ~operation:"list_comments")
```

Rows are decoded in query order. Decoding is fail-fast:

```text
query fails                  -> Error mapped database failure
query returns []             -> Ok []
all rows decode              -> Ok decoded_values
row N fails to decode        -> Error from row N; later rows are not decoded
```

Fail-fast behavior is appropriate because invalid persisted data is an
infrastructure fault, not a collection of client-correctable errors.

## Writing a row decoder

A decoder should be a small named function with this shape:

```ocaml
'row -> ('domain, App_error.t) result
```

When a row type is shared by several operations, accept the operation name so
diagnostics identify the active query:

```ocaml
let decode_article_row ~operation (row : Queries.get_article_row) =
  let open Result.Syntax in
  let parse field = stored ~operation ~field in
  let+ slug = parse "slug" Slug.parse row.slug
  and+ title = parse "title" Title.parse row.title in
  Article.{ (* map raw and decoded fields here *) }
```

The decoder performs persistence validation and mapping together because the
domain record cannot be constructed until opaque values have been parsed.
The `decode_*_row` name makes both responsibilities explicit.

## Error propagation

There are two error sources, and the helpers preserve their distinction.

### Query and connection failures

The helpers obtain a pooled connection and run the statement. They translate
`Caqti_error.t` through `Orest_qb.Postgres_error.to_app_error`, using the
statement's operation name. The decoder does not run if
query execution fails.

### Invalid stored values

For a decoder with several stored fields, write one small `stored` helper that
runs a domain parser and turns its string error into an `App_error.t`, then
partially apply the operation once with `let parse field = stored ~operation ~field`.
This is ordinary function application rather than a stateful decoder object. Build
the error with `App_error.infrastructure_failure`, using:

- component `postgresql`;
- the query operation;
- the stored field name;
- failure kind `Unexpected`;
- a diagnostic intended for server logs rather than HTTP clients.

The HTTP layer continues to return a redacted server error.

## When not to use these helpers

Use `Database.fetch_all` when conversion is total and cannot fail:

```ocaml
let open App_effect.Syntax in
let+ rows = Database.fetch_all database (Queries.list_tags ()) in
List.map (fun row -> row.tag) rows
```

Use `Database.run` for several reads that must share a connection, such as
fetching a page and its total count:

```ocaml
Database.run ~operation database (fun db ->
  let open Lwt_result.Syntax in
  let* rows = Qb_lwt.fetch_all db (Queries.list_page ~limit ~offset) in
  let+ count = Qb_lwt.fetch_one db (Queries.count ()) in
  (rows, count))
```

Use `Database.with_transaction` when writes must commit or roll back together.
Use `Database.transaction` to pass a scoped database to several repositories, so
services take the scope as a function argument rather than naming the adapter. Query-decoding helpers
called with a scoped handle share its connection and transaction; helpers called
with the pool still acquire a connection per query. See
[Derived boundaries](derived-boundaries.md) for lifecycle guarantees and row derivation.

Do not use `execute_first` where exactly one row is required. Use `execute_one`
when decoding can fail, or `Database.fetch_all` and a total mapping when it cannot.

## Adding a repository query

For a unique lookup:

1. write `decode_<resource>_row` beside the repository;
2. parse stored fields represented by opaque domain types;
3. call `Database.execute_first` with the generated query and decoder;
4. let the application layer decide whether `None` means not found.

For a list query:

1. reuse or write a named row decoder;
2. call `Database.execute_list`;
3. preserve ordering established by SQL;
4. keep pagination and count orchestration outside the helper.

This keeps repositories concise while retaining visible typed boundaries among
SQL execution, persistence validation, and domain mapping.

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

The generated descriptor preserves the sqlc annotation as a phantom
cardinality. `:one`, `:many`, and `:exec` produce `Queries.one`,
`Queries.many`, and `Queries.exec` descriptors respectively. Their GADT
constructors connect each tag to the generated execution function and result
type. Database helpers can therefore restrict the query shapes they accept;
using `execute_one` with a `:many` query, for example, is a compile-time error.
See [Typed sqlc query cardinality](typed-query-cardinality.md) for the complete
generator-to-repository type flow and GADT explanation.

## Responsibilities and type flow

```text
Queries.*.execute
  -> raw generated rows or Caqti_error.t
Database.execute
  -> raw generated rows or App_error.t
Stored_value.parse / map_first / map_list
  -> domain values or App_error.t
Repository
  -> port result expressed in domain types
```

The combinators compose existing boundaries:

```text
Database.execute_one  = Database.execute + decode one returned row
Database.execute_first = Database.execute + Stored_value.map_first
Database.execute_list  = Database.execute + Stored_value.map_list
```

They do not know which fields exist or how a domain value is built. That stays
in a named repository decoder such as `decode_article_row`.

## `execute_one`

Use `execute_one` when the generated query contract returns exactly one row and
that row requires fallible persistence decoding:

```ocaml
Database.execute_one database Queries.CreateAppUser.query params
  ~decode:(decode_user_row ~operation:Queries.CreateAppUser.operation)
```

There is no `option` in its result because empty-result behavior belongs to the
generated `:one` query contract. Its type accepts only a `Queries.one`
descriptor. Query errors are mapped before decoding, and decoder
errors are returned unchanged. If conversion is infallible, prefer
`Database.execute |> Lwt_result.map` rather than wrapping a total mapping in
`Ok` solely to use this helper.

## `execute_first`

Use `execute_first` for a generated query returning a row list when only its
first row is meaningful:

```ocaml
Database.execute_first database Queries.GetArticle.query
  {
    viewer_id = Option.map User_id.to_int64 viewer_id;
    slug = Slug.to_string slug;
  }
  ~decode:(decode_article_row ~operation:Queries.GetArticle.operation)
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
duplicates would themselves indicate corruption. The helper accepts only a
generated `:many` descriptor; choosing only the first row remains an explicit
repository policy layered on that exact sqlc cardinality.

## `execute_list`

Use `execute_list` when every returned row must become a domain value:

```ocaml
Database.execute_list database Queries.ListComments.query
  {
    viewer_id = Option.map User_id.to_int64 viewer_id;
    slug = Slug.to_string slug;
  }
  ~decode:(decode_comment_row ~operation:Queries.ListComments.operation)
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
  let parse field = Stored_value.parse ~operation ~field in
  let+ name = parse "name" Entry_name.parse row.name
  and+ format = parse "format" Entry_format.of_string row.format in
  Entry.{ (* map raw and decoded fields here *) }
```

The decoder performs persistence validation and mapping together because the
domain record cannot be constructed until opaque values have been parsed.
The `decode_*_row` name makes both responsibilities explicit.

## Error propagation

There are two error sources, and the helpers preserve their distinction.

### Query and connection failures

`Database.execute` obtains a pooled connection and invokes the generated query.
It translates `Caqti_error.t` through `Postgres_error.to_app_error`, using the
operation name packaged with the generated query. The decoder does not run if
query execution fails.

### Invalid stored values

For a decoder with several stored fields, partially apply the operation once
with `let parse field = Stored_value.parse ~operation ~field`. This is ordinary
function application rather than a stateful decoder object. A domain parser's
string error becomes `App_error.Infrastructure_failure` with:

- component `postgresql`;
- the query operation;
- the stored field name;
- failure kind `Unexpected`;
- a diagnostic intended for server logs rather than HTTP clients.

The HTTP layer continues to return a redacted server error.

## When not to use these helpers

Use plain `Database.execute` when conversion is total and cannot fail:

```ocaml
Database.execute database Queries.ListTags.query ()
|> Lwt_result.map (List.map (fun row -> row.tag))
```

Use `Database.with_connection` for multiple reads that must share a connection,
such as fetching a page and its total count:

```ocaml
Database.with_connection ~operation database (fun connection ->
  let open Lwt_result.Syntax in
  let* rows = QueryRows.execute connection params in
  let+ count = QueryCount.execute connection count_params in
  (rows, count))
```

Use `Database.with_transaction` when writes must commit or roll back together.
Use `Database.transaction` to pass a scoped database to several repositories;
application services reach it through the `Transaction_port` domain port and the
`Repository_set` it scopes, not by naming the adapter. Query-decoding helpers
called with a scoped handle share its connection and transaction; helpers called
with the pool still acquire a connection per query. See
[Derived boundaries](derived-boundaries.md) for lifecycle guarantees and row derivation.

Do not use `execute_first` for a query whose generated result is one row rather
than a list. Use `execute_one` when decoding can fail, or `Database.execute`
followed by `Lwt_result.map` when conversion is total.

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

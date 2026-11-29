# Your first API in 15 minutes

This tutorial changes a working API on PostgreSQL and follows the change from the
database to the test. You will run the [starter](../../starter/README.md), a notes API,
then let a note be **pinned** and filter the list by it: one migration, one column, one
field on the wire, one query parameter, and a test that pins all of it.

Along the way you will see what orest derives for you: request validation, the `422`
errors, the OpenAPI document, and the docs page all follow from the declarations, with
no second place to update.

The times are a guide. Setting up OCaml is not counted; do it first.

## Before you start

Follow [project setup](setup.md) until `make check` passes, then start the database:

```sh
docker compose up -d db
export DATABASE_URL=postgresql://orest:orest@localhost:5439/orest
```

Run every command from the repository root. The tutorial edits files under `starter/`;
`git checkout starter` puts them back when you are done.

## 1. Run it (3 minutes)

Apply the starter's migration and start the server:

```sh
qb-migrate up -m starter/db/migrations
opam exec -- dune exec ./starter/bin/main.exe
```

In a second terminal, create a note and list them. Reading is public; writing needs the
bearer token the server started with (`dev-token` unless `NOTES_TOKEN` says otherwise).

```sh
curl -X POST localhost:8080/notes -H 'Authorization: Bearer dev-token' \
  -H 'Content-Type: application/json' -d '{"title":"hello","body":"world"}'
curl localhost:8080/notes
```

```json
{"id":1,"title":"hello","body":"world"}
[{"id":1,"title":"hello","body":"world"}]
```

Send the same title again. Titles are unique in the database, and the error names the
field:

```json
{"error":"title has already been taken","code":"invalid_input",
 "details":[{"field":"title","message":"has already been taken"}]}
```

Open <http://localhost:8080/docs>: the five operations, their schemas and their errors,
none of it written by hand.

## 2. Read the four files (3 minutes)

| File | What it holds |
| --- | --- |
| `starter/db/migrations/001_notes.sql` | The table. `qb-migrate` applies it and checks the database still matches. |
| `starter/src/notes.ml` | The whole feature: the table as qb sees it, the wire types, the changesets that validate writes, and five endpoints. |
| `starter/bin/main.ml` | Connects to PostgreSQL and serves the endpoints with the standard middleware. |
| `starter/test/notes_test.ml` | Drives the same handler in process, on a database created for the test. |

Read `notes.ml` from the top. Each endpoint is one `Endpoint.implement` with a `Spec`
(method, route, body, response, security) and a handler. The route's type decides the
handler's arguments: `Route.(root / "notes" /: note_id)` gives the handler an `int`
id, already parsed. A malformed id is answered `422` before your code runs.

## 3. Add the column (1 minute)

Stop the server. A migration is a new numbered file; an applied one is never edited.
Create `starter/db/migrations/002_pinned_notes.sql`:

```sql
-- A note can be pinned to the top of the list.
ALTER TABLE notes ADD COLUMN pinned BOOLEAN NOT NULL DEFAULT false;
```

```sh
qb-migrate up -m starter/db/migrations
```

```text
applied 002_pinned_notes.sql
the database matches the migrations
```

## 4. Teach the table, and let the compiler lead (3 minutes)

In `notes.ml`, the `Table` module describes the row qb reads. Add the field and its
column:

```ocaml
type t = {
  id : int;
  title : string;
  body : string;
  pinned : bool;
  created_at : Ptime.t;
}

let pinned = Qb.column "pinned" Qb.bool (fun n -> n.pinned)
```

Build:

```sh
opam exec -- dune build ./starter
```

```text
File "starter/src/notes.ml", line 30, characters 9-40:
30 |          { id; title; body; created_at }))
              ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
Error: Some record fields are undefined: pinned
```

That is the next place to change. Read the column where the row is built:

```ocaml
         and+ body = col body
         and+ pinned = col pinned
         and+ created_at = col created_at in
         { id; title; body; pinned; created_at }))
```

Now put it on the wire. The response type gains the field; the request takes it as
optional, so a client that does not send it leaves it alone:

```ocaml
type note = { id : int; title : string; body : string; pinned : bool }
[@@deriving response_codec]

type note_input = {
  title : string;
  body : string option; [@default None]
  pinned : bool option; [@default None]
}
[@@deriving request_codec]

let note_of_row (row : Table.t) =
  { id = row.id; title = row.title; body = row.body; pinned = row.pinned }
```

Only the fields changed. The one-word `[@@deriving response_codec]` and
`[@@deriving request_codec]` lines already derive the JSON encoder and the strict
decoder, the schema, and the typed codecs the endpoints take, so they pick up the new
field on the next build.

A write goes through a changeset, so the last step is to put the new value in it when
the client sent one. Replace `changes`:

```ocaml
let changes (input : note_input) cs =
  let cs = Qb.Changeset.put Table.title (String.trim input.title) cs in
  let cs =
    match input.body with
    | Some body -> Qb.Changeset.put Table.body body cs
    | None -> cs
  in
  match input.pinned with
  | Some pinned -> Qb.Changeset.put Table.pinned pinned cs
  | None -> cs
```

The build is clean again. The `Table` module is kept in step with the migrations by
hand; if they disagree, the starter's test fails, because it builds its database from
the migrations.

## 5. Filter by a query parameter (2 minutes)

A query parameter is declared once, next to `note_id`. Its codec parses the value, so
the handler receives a `bool option`:

```ocaml
let pinned_filter =
  Request_decoder.optional_query ~name:"pinned"
    ~description:"Only notes that are, or are not, pinned" Scalar_codec.bool
```

Attach it to the `listNotes` route with `/?`:

```ocaml
         Route.(root / "notes" /? pinned_filter))
```

Build. The route now hands its handler one more argument, and the compiler says so:

```text
File "starter/src/notes.ml", line 135, characters 6-10:
135 |       list;
            ^^^^
Error: The value list has type
         unit -> unit -> Table.t list App_kernel.App_effect.t
       but an expression was expected of type
         bool option -> unit -> unit -> Table.t list App_effect.t
       Type unit is not compatible with type bool option
```

The filter comes first, after any path parameters, then the authentication context and
the body (both `()` for a public `GET`). Take it, and add the condition when it is
there:

```ocaml
  let list pinned () () =
    Database.run ~operation:"list_notes" database (fun db ->
        let notes = Qb.(from Table.table |> order_by [ asc Table.id ]) in
        match pinned with
        | None -> Qb_lwt.all db notes
        | Some pinned ->
            Qb.(notes |> where Ops.(Table.pinned = pinned) |> Qb_lwt.all db))
```

Run the server again and try it:

```sh
curl -X POST localhost:8080/notes -H 'Authorization: Bearer dev-token' \
  -H 'Content-Type: application/json' -d '{"title":"groceries","pinned":true}'
curl 'localhost:8080/notes?pinned=true'
curl 'localhost:8080/notes?pinned=maybe'
```

```json
[{"id":3,"title":"groceries","body":"","pinned":true}]
{"error":"pinned must be true or false","code":"invalid_input",
 "details":[{"field":"pinned","message":"must be true or false"}]}
```

(The id is 3 because the duplicate in step 1 used up 2.) Reload `/docs`: `listNotes`
lists the `pinned` parameter with its description, and the schemas show the new field.
You wrote neither.

## 6. Pin it with a test (3 minutes)

The test creates its own database on the server `DATABASE_URL` names and drops it
afterwards. Run it:

```sh
opam exec -- dune test starter
```

It fails, and says why:

```text
Fatal error: exception Failure("JSON at $/pinned: unexpected field with value false
Response body:
{"id":1,"title":"First","body":"x","pinned":false}")
```

`Http_assert.json` compares the whole body, so a new field is a visible change, not a
silent one. Add `("pinned", `Bool false)` to the two expected notes, then assert the new
behaviour before the reads at the end of the test:

```ocaml
  let pinned =
    write ~method_:`POST ~json:{|{"title":"Pinned","pinned":true}|} "/notes"
  in
  Http_assert.status 201 pinned;
  Http_assert.json
    (`List [ Yojson.Safe.from_string pinned.body ])
    (send "/notes?pinned=true");
  Http_assert.json
    (`List [ Yojson.Safe.from_string updated.body ])
    (send "/notes?pinned=false");
  Http_assert.status 422 (send "/notes?pinned=maybe");
```

The pinned note is still there when the test deletes note 1, so the final list is no
longer empty. Change the last check to expect it:

```ocaml
  Http_assert.json (`List [ Yojson.Safe.from_string pinned.body ]) (send "/notes");
```

Run `opam exec -- dune test starter` again; it passes silently.

## What you changed, and what you did not

You wrote a migration, a column, two record fields, a changeset line, a query input and
its condition, and the tests. You did not write:

- JSON parsing or the `422` for a wrong type, an unknown field, or `pinned=maybe`;
- the encoder, decoder, or schema functions: one deriver on each type derives them;
- the OpenAPI parameter and schema, or the `/docs` page;
- a route table: the route, its parameters and the handler's arguments are one value.

## Where next

- **Your own project.** [Copy the starter](../../starter/README.md#copy-it-into-a-new-project)
  into a new repository.
- **A new resource.** `make new-dto name=Widget` prints a response and request type
  pair, and `make new-endpoint name=getWidget` (or `listWidgets`, `createWidget`,
  `updateWidget`, `deleteWidget`) an endpoint over them, ready to paste into a module
  beside `notes.ml`.
- **Many queries.** Keep SQL in `.sql` files and generate its types:
  [typed queries with qb](typed-queries.md).
- **Real users.** [Typed authentication contexts](typed-authentication-contexts.md)
  replace the starter's single token.
- **How the codecs work.** [Request and response codecs, step by
  step](codec-derivers-tutorial.md): renaming, constraints, parsing fields into domain
  types, cross-field rules, and which mistakes are a `400` and which a `422`.
- **How the types work.** The [type-indexed endpoint tutorial](type-indexed-endpoint-tutorial.md)
  and [where a handler's arguments come from](curried-handler-arguments.md).
- **A larger application.** The [reading guide](reading-guide.md) and the
  [dependency and directory guide](dependency-and-directory-guide.md) show how the
  pieces fit together; [ports and adapters](ports-and-adapters.md) is the structure
  to grow into once one module is no longer enough.

# Lwt in the Orest API

This document explains what Lwt is, how it works, and how an HTTP request flows
through Lwt, the HTTP server (`orest-http-cohttp`, over `cohttp-lwt-unix`), the database pool, Caqti, PostgreSQL, and back to the client,
using the [PostgreSQL starter](../../starter/README.md) as the example.

## The short version

Lwt is an OCaml library for asynchronous, cooperative concurrency.

The type:

```ocaml
'a Lwt.t
```

means:

> A promise for a value of type `'a` that may become available later.

For example:

```ocaml
string Lwt.t
```

is a promise that will eventually produce a string, while:

```ocaml
Http.response Lwt.t
```

is a promise that will eventually produce an HTTP response.

An `Lwt.t` is conceptually similar to a JavaScript `Promise`, but it is not an
OS thread and does not automatically move work to a background CPU thread.
Lwt tasks normally run on one event-loop thread and cooperate by yielding while
they wait for I/O.

## Why the backend needs Lwt

A web server spends much of its time waiting:

- waiting for a request body to arrive over the network;
- waiting for a database connection from the pool;
- waiting for PostgreSQL to execute a query;
- waiting while response bytes are sent to the client.

Blocking the whole server during those waits would prevent it from handling
other requests. With Lwt, the current request yields at an asynchronous
operation. The event loop can then advance other requests and resume the first
one when its I/O is ready.

```text
Request A: read body -> wait for DB -----------------> resume -> respond
Request B:                    read -> query -> respond
Request C:                            read -> respond
```

This is **concurrency**, because several request workflows can be in progress.
It is not necessarily **parallelism**, because ordinary OCaml code in these
workflows usually executes on the same OS thread.

## The Lwt promise model

An Lwt promise is in one of three conceptual states:

```text
Sleeping  --resolve-->  Returned with a value
    |
    +-----reject----->  Failed with an exception
```

- **Sleeping**: the result is not available yet.
- **Returned**: the computation completed with a value.
- **Failed**: the computation completed by raising an exception.

Code can attach a continuation to a sleeping promise. When the promise is
resolved, Lwt schedules that continuation to run. A promise that is already
resolved can have its continuation scheduled immediately by Lwt.

The event loop is ultimately responsible for noticing events such as readable
sockets or completed database operations and waking the relevant promises.
`cohttp-lwt-unix` and `caqti-lwt` integrate their network operations with this event loop.

## The three core operations used here

### `Lwt.return`

```ocaml
Lwt.return : 'a -> 'a Lwt.t
```

`Lwt.return value` creates an already-resolved promise containing `value`.
It does not start a thread or delay execution.

For example, after synchronously parsing JSON, this project wraps the result so
that every branch has the asynchronous return type expected by the caller:

```ocaml
| `Assoc fields -> Lwt.return (Ok fields)
| _ -> Lwt.return (Error "request body must be a JSON object")
```

### `Lwt.bind` and `let*`

```ocaml
Lwt.bind : 'a Lwt.t -> ('a -> 'b Lwt.t) -> 'b Lwt.t
```

`bind` sequences two asynchronous stages. This project opens `Lwt.Syntax`, so
it normally uses `let*` syntax:

```ocaml
let* body = read_body ~max_bytes request in
use_body body
```

This is approximately:

```ocaml
Lwt.bind (read_body ~max_bytes request) (fun body ->
  use_body body)
```

If the body is not ready, this workflow yields. When it arrives, Lwt calls the
continuation with the actual `string` bound to `body`.

The expression after `in` must itself return an Lwt promise. This preserves one
flat asynchronous chain instead of producing a nested `'b Lwt.t Lwt.t`.

### `Lwt.map`

```ocaml
Lwt.map : ('a -> 'b) -> 'a Lwt.t -> 'b Lwt.t
```

`map` synchronously transforms the eventual value of a promise. It is useful
when the transformation does not itself perform asynchronous work.

For example, converting the rows of a qb query into wire values:

```ocaml
Qb.(from Table.table |> Qb_lwt.all db)
|> Lwt.map (Result.map (List.map note_of_row))
```

The query produces a promise containing either the rows or an error. Once it
finishes, `Result.map` converts only the successful rows, here into the starter's
`note` records.

## `Lwt.t` and `result` are different layers

A qb query run on a connection returns a type such as:

```ocaml
(row option, Caqti_error.t) result Lwt.t
```

Read the type from the outside inward:

1. `Lwt.t`: the operation completes asynchronously.
2. `result`: after completion, it is either `Ok row` or `Error db_error`.

```text
Lwt promise
└── result
    ├── Ok row
    └── Error database_error
```

Therefore this code:

```ocaml
let* result = Qb.(from Table.table |> where Ops.(Table.id = id) |> Qb_lwt.first db) in
match result with
| Ok (Some row) -> ...
| Ok None -> ...
| Error db_error -> ...
```

performs two separate actions:

- `let*` waits for and unwraps the outer Lwt promise;
- `match` handles the inner success-or-error value.

Lwt failure is a third consideration. An exception raised inside an Lwt chain
can reject the promise instead of producing `Error`. Expected database failures
are represented explicitly with `result` by Caqti, and `Orest_qb.Database.run`
turns a `Caqti_error.t` into an `App_error.t`, so application code works with
`'a App_effect.t = ('a, App_error.t) result Lwt.t`; unexpected exceptions must
be handled with Lwt exception-handling functions or by the server's outer
exception boundary (`Error_policy.guard`, applied by `Server.handler`).

## End-to-end: `POST /notes`

The walk-through follows `createNote` in the
[PostgreSQL starter](../../starter/src/notes.ml). Consider this request:

```http
POST /notes
Authorization: Bearer <token>
Content-Type: application/json

{"title":"Groceries","body":"milk, eggs"}
```

### 1. The router selects the endpoint handler

The starter declares the endpoint:

```ocaml
Endpoint.implement ~auth:writer
  (Spec.post ~tags ~operation_id:"createNote" ~body:note_input_codec
     ~response:(Response.json ~status:`Created note_codec)
     ~security:(Authentication.security writer)
     Route.(root / "notes"))
  create
```

The endpoint compiler turns that declaration into a transport-neutral handler,
`Http.request -> Http.response Lwt.t`, and `Router` serves it as a route. Every
handler in the stack, middleware included, has the shape `Http.handler`:

```ocaml
Http.request -> Http.response Lwt.t
```

The server calls the handler and receives a promise for the eventual response.
`Lwt_main.run` around `Server.run` (in `starter/bin/main.ml`) drives the Lwt event
loop; application code does not call `Lwt_main.run` for each request.

### 2. Authentication runs before the body is read

`writer` is a bearer policy. It reads the `Authorization` header and calls the
starter's check, which answers immediately with `App_effect.return "writer"` or
`App_effect.fail App_error.Invalid_credentials`. A real service would await a
database lookup here; the shape is the same either way.

### 3. The endpoint reads the request body

The compiled handler reads the body through `Request_body.decode_body`, which
calls:

```ocaml
let* body = read_body ~max_bytes request in
```

`read_body` pulls chunks from `(Http.body request).read ()` until the stream ends
or the size limit is passed. Reading may wait for network input, so it returns a
`(string, Request_error.t) result Lwt.t`. While it is sleeping, the event loop can
work on other connections. When the bytes arrive, the promise resolves and
execution resumes with the body.

### 4. JSON is parsed synchronously

`note_input_of_yojson` (derived by `ppx_deriving_yojson`) only operates on values
already in memory and needs no Lwt. A malformed body becomes a `422` before the
handler runs; otherwise the handler receives a `note_input`.

### 5. The handler builds a changeset and inserts it

```ocaml
let create _writer input =
  Qb.Changeset.for_insert Table.table
  |> changes input |> validated
  |> Database.insert_changeset ~operation:"create_note" database
```

Building and validating the changeset is synchronous. `insert_changeset` returns a
`Table.t App_effect.t`: it waits asynchronously for a pooled connection, runs the
`INSERT`, and returns the connection to the pool. Caqti's `Caqti_lwt.CONNECTION`
interface makes database I/O return an Lwt promise, so other Lwt tasks run while
PostgreSQL processes the SQL. A duplicate title, refused by the table's unique
constraint, resolves the promise with `Error (App_error.Invalid_input ...)`.

### 6. The endpoint encodes the response

The compiled endpoint encodes the stored row with `note_codec` (which maps a
`Table.t` to the wire `note` through `note_of_row`) and returns an
`Http.response Lwt.t`:

```ocaml
Http.json ~status:`Created
  (Yojson.Safe.to_string (Api_codec.Response.encode note_codec row))
```

### 7. The CORS middleware awaits the response

The router is wrapped by `Server`. A middleware such as CORS calls the inner
handler and waits for its response:

```ocaml
let cors_middleware inner request =
  let* response = inner request in
  Lwt.return
    (List.fold_left
       (fun response (name, value) -> Http.add_header response name value)
       response cors_headers)
```

It adds headers to the completed response, then returns an already-resolved
promise. The server takes the final response and writes it to the network.

The complete path is:

```text
Lwt event loop (orest-http-cohttp)
  -> compiled endpoint handler
  -> bearer authentication                : App_effect.t
  -> read_body                            : result Lwt.t
  -> decode note_input                    : result
  -> Database.insert_changeset            : Table.t App_effect.t
  -> PostgreSQL
  -> note_codec + Http.json               : Http.response Lwt.t
  -> CORS and the rest of the middleware
  -> server sends response
```

## The other endpoints follow the same pattern

- `listNotes` awaits `Database.run` over `Qb_lwt.all` and encodes a list.
- `getNote` decodes the `id` path parameter, then awaits the lookup.
- `updateNote` waits for the bounded body, then awaits the lookup and
  `Database.update_changeset`.
- `deleteNote` awaits a delete count and answers `204`, or `404` when nothing
  was deleted.
- `/health/live` performs no application I/O, but still returns the
  asynchronous `Http.response Lwt.t`.

## Cooperative scheduling and blocking code

Lwt can switch to another task only when control returns to Lwt, normally at an
asynchronous operation. A long synchronous computation does not automatically
yield merely because its surrounding function returns `Lwt.t`.

For example, this would block the event-loop thread until the loop finishes:

```ocaml
let handler _request =
  expensive_cpu_loop ();
  Lwt.return (Http.empty `No_Content)
```

Likewise, a blocking system or database API that is unaware of Lwt can block
all request workflows on that event-loop thread. The project avoids this for
HTTP and PostgreSQL by using `cohttp-lwt-unix` and `Caqti_lwt`, whose I/O integrates with
Lwt.

Use the following mental rule:

> Lwt makes waiting efficient; it does not make CPU-heavy or blocking code
> parallel by itself.

## A practical reading guide

When reading this project, translate common forms as follows:

```ocaml
'a Lwt.t
```

“A promise that will eventually contain an `'a`.”

```ocaml
let* x = operation in
next x
```

“Wait cooperatively for `operation`; resume this workflow with its value as
`x`; then continue with another Lwt computation.”

```ocaml
Lwt.return x
```

“Create an already-completed promise containing `x`.”

```ocaml
Lwt.map f operation
```

“When `operation` completes, synchronously transform its value with `f`.”

```ocaml
('a, 'error) result Lwt.t
```

“Wait asynchronously, then receive either `Ok value` or `Error error`.”

That last type captures most of this backend's database workflow:

> PostgreSQL is working asynchronously; when it finishes, the handler receives
> either the requested value or a database error, turns that into an `Http`
> response, and lets the server send it to the client.

# Lwt in the Todo Backend

This document explains what Lwt is, how it works, and how an HTTP request flows
through Lwt, Dream, the database pool, Caqti, PostgreSQL, and back to the client
in this project.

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
Dream.response Lwt.t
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
Dream and `caqti-lwt` integrate their network operations with this event loop.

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
let* body = Dream.body request in
use_body body
```

This is approximately:

```ocaml
Lwt.bind (Dream.body request) (fun body ->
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

The generated query layer does this:

```ocaml
Db.find request (encode_params params)
|> Lwt.map (Result.map decode_row)
```

The database call produces a promise containing either a raw row or an error.
Once it finishes, `Result.map decode_row` converts only the successful raw row
into the project's `todo_row` record.

## `Lwt.t` and `result` are different layers

Database functions in this project return types such as:

```ocaml
(row, Caqti_error.t) result Lwt.t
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
let* result = Queries.CreateTodo.execute db params in
match result with
| Ok todo -> ...
| Error db_error -> ...
```

performs two separate actions:

- `let*` waits for and unwraps the outer Lwt promise;
- `match` handles the inner success-or-error value.

Lwt failure is a third consideration. An exception raised inside an Lwt chain
can reject the promise instead of producing `Error`. Expected database failures
are represented explicitly with `result` by Caqti; unexpected exceptions must
be handled with Lwt exception-handling functions or by Dream's outer error
handling.

## End-to-end: `POST /todos`

Consider this request:

```http
POST /todos
Content-Type: application/json

{"title":"Learn Lwt"}
```

### 1. Dream selects the handler

The route is registered in `main.ml`:

```ocaml
Dream.post "/todos" create
```

Conceptually, a Dream handler has this shape:

```ocaml
Dream.request -> Dream.response Lwt.t
```

Dream calls `create request` and receives a promise for the eventual response.
Dream's server runtime drives the Lwt event loop; application code does not call
`Lwt_main.run` for each request.

### 2. The handler reads the request body

`create` calls:

```ocaml
let* parsed = object_body request in
```

Inside `object_body`:

```ocaml
let* body = Dream.body request in
```

Reading the body may wait for network input, so `Dream.body request` returns a
`string Lwt.t`. While it is sleeping, the event loop can work on other
connections. When the bytes arrive, the promise resolves and execution resumes
with `body : string`.

### 3. JSON is parsed and validated synchronously

`Yojson.Safe.from_string`, `title_field`, `bool_field`, and `order_field` only
operate on values already in memory. They do not need Lwt.

Parsing produces a regular `result`, which `object_body` wraps with
`Lwt.return`. Thus its overall type is conceptually:

```ocaml
(json_fields, string) result Lwt.t
```

After `create` uses `let*`, only the inner result remains:

```ocaml
match parsed with
| Error message -> error message
| Ok fields -> ...
```

### 4. The handler borrows a database connection

The validated fields become `Queries.CreateTodo.params`. The handler then
runs:

```ocaml
let* result =
  with_database (fun db -> Queries.CreateTodo.execute db params)
in
```

`with_database` delegates to:

```ocaml
Runtime.Database.use pool operation
```

This waits asynchronously for a pooled connection if necessary, runs the
operation, and manages returning the connection to the pool.

### 5. Caqti sends the query to PostgreSQL

The generated `CreateTodo.execute` calls:

```ocaml
Db.find request (encode_params params)
```

The `Caqti_lwt.CONNECTION` interface makes database I/O return an Lwt promise.
The promise sleeps while PostgreSQL processes the SQL. Other Lwt tasks may run
during that time.

When PostgreSQL replies, Caqti resolves it with a `result`. The subsequent
`Lwt.map (Result.map decode_row)` converts a successful wire-level row into:

```ocaml
type todo_row = {
  id : int64;
  title : string;
  completed : bool;
  order : int32;
}
```

The effective query result is:

```ocaml
(todo_row, database_error) result Lwt.t
```

### 6. The handler builds an HTTP response

The handler's `let*` receives the database `result`:

```ocaml
match result with
| Ok todo -> json ~status:`Created (todo_row_json todo)
| Error db_error ->
    error ~status:`Internal_Server_Error (Caqti_error.show db_error)
```

Both branches return `Dream.response Lwt.t`, so the complete `create` function
also returns `Dream.response Lwt.t`.

### 7. The CORS middleware awaits the response

The router is wrapped by `cors`. The middleware calls the inner handler and
waits for its response:

```ocaml
let cors inner request =
  let* response = inner request in
  List.iter
    (fun (name, value) -> Dream.add_header response name value)
    cors_headers;
  Lwt.return response
```

It adds headers to the completed response, then returns an already-resolved
promise. Dream takes the final response and writes it to the network.

The complete path is:

```text
Dream event loop
  -> create request
  -> Dream.body                         : string Lwt.t
  -> parse and validate                 : result
  -> Database.use pool
  -> Queries.CreateTodo.execute         : result Lwt.t
  -> PostgreSQL
  -> decode todo row
  -> Dream.json                         : Dream.response Lwt.t
  -> CORS middleware
  -> Dream sends response
```

## The other handlers follow the same pattern

- `get_all` awaits `ListTodos.execute`, then converts every row to JSON.
- `get_one` parses the path parameter synchronously, then awaits
  `GetTodo.execute`.
- `patch` awaits the request body, validates optional fields, and then awaits
  `PatchTodo.execute`.
- `delete_one` and `delete_all` await database commands whose successful value
  is `unit`.
- `options` performs no application I/O, but still returns Dream's asynchronous
  response type.

## Cooperative scheduling and blocking code

Lwt can switch to another task only when control returns to Lwt, normally at an
asynchronous operation. A long synchronous computation does not automatically
yield merely because its surrounding function returns `Lwt.t`.

For example, this would block the event-loop thread until the loop finishes:

```ocaml
let handler _request =
  expensive_cpu_loop ();
  Dream.empty `No_Content
```

Likewise, a blocking system or database API that is unaware of Lwt can block
all request workflows on that event-loop thread. The project avoids this for
HTTP and PostgreSQL by using Dream and `Caqti_lwt`, whose I/O integrates with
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
> either the requested value or a database error, turns that into a Dream
> response, and lets Dream send it to the client.

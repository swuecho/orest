# Lwt in the Orest API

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
into the project's `app_user_row` record.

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
let* result = Queries.CreateAppUser.execute db params in
match result with
| Ok account -> ...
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

## End-to-end: `POST /api/users`

Consider this request:

```http
POST /api/users
Content-Type: application/json

{"user":{"username":"alice","email":"alice@example.com","password":"password123"}}
```

### 1. Dream selects the endpoint handler

The account controller registers the route:

```ocaml
Endpoint.post Route.(root / "api" / "users") register
  ~auth:Authentication.public
  ~body:Account_dto.registration_codec
  ~response:(user_response ~status:`Created "Registered user")
```

The endpoint compiler turns that declaration into a transport-neutral handler,
`Http.request -> Http.response Lwt.t`, and `Dream_adapter` serves it as a Dream
handler with the shape:

```ocaml
Dream.request -> Dream.response Lwt.t
```

Dream calls the handler and receives a promise for the eventual response. Dream's
server runtime drives the Lwt event loop; application code does not call
`Lwt_main.run` for each request.

### 2. The endpoint reads the request body

The compiled handler reads the body through `Request_body.decode_body`, which
calls:

```ocaml
let* body = Dream.body request in
```

Reading the body may wait for network input, so `Dream.body request` returns a
`string Lwt.t`. While it is sleeping, the event loop can work on other
connections. When the bytes arrive, the promise resolves and execution resumes
with `body : string`.

### 3. JSON is parsed and validated synchronously

`Account_dto.registration_request_of_yojson` and `validate_registration` only
operate on values already in memory. They do not need Lwt.

Parsing produces a regular `result`. The compiled handler turns validation
failures into an `App_error.Invalid_input` and proceeds only with an
`Account_input.registration`.

### 4. The service calls the repository port

The handler passes the validated input to the service:

```ocaml
let register _actor registration _params = service.register registration
```

`Account_service.register` hashes the password with Argon2, then calls the
`accounts` port:

```ocaml
let* account =
  accounts.create ~email:registration.email
    ~username:registration.username ~password_hash
in
```

### 5. The adapter sends the query to PostgreSQL

`Postgres_account_repository.create` runs the generated query through the
`Database` runtime:

```ocaml
Database.execute_one database Queries.CreateAppUser.query
  { email; username; password_hash }
  ~decode:decode_account_row
```

`Database.execute_one` waits asynchronously for a pooled connection, runs the
operation, and returns the connection to the pool. Caqti's
`Caqti_lwt.CONNECTION` interface makes database I/O return an Lwt promise, so
other Lwt tasks run while PostgreSQL processes the SQL.

When PostgreSQL replies, Caqti resolves it with a `result`, and
`decode_account_row` converts the wire-level row:

```ocaml
type app_user_row = {
  id : int64;
  email : string;
  username : string;
  password_hash : string;
  bio : string option;
  image : string option;
}
```

into the domain `Account.t`, parsing the email and username through
`Stored_value.parse`.

### 6. The service issues a token, the endpoint encodes the response

`Account_service.register` returns `(account, token)` after `Token_service.issue`.
The compiled endpoint then encodes the response and returns
`Dream.response Lwt.t`:

```ocaml
Dream.json ~status:`Created
  (Yojson.Safe.to_string
     (Api_codec.Response.encode Account_dto.response_codec value))
```

### 7. The CORS middleware awaits the response

The router is wrapped by `Server`. `cors_middleware` calls the inner handler and
waits for its response:

```ocaml
let cors_middleware inner request =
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
  -> compiled endpoint handler
  -> Dream.body                          : string Lwt.t
  -> decode + validate                   : result
  -> Account_service.register
  -> Database.execute_one                : result Lwt.t
  -> PostgreSQL
  -> decode app_user_row into Account.t
  -> Account_dto.response_codec + Dream.json : Dream.response Lwt.t
  -> CORS middleware
  -> Dream sends response
```

## The other endpoints follow the same pattern

- `listProjectRegistryEntries` awaits `Database.execute_list` and encodes a list.
- `getProjectRegistryEntry` decodes the path parameter, then awaits the service.
- `updateProjectRegistryEntry` waits for the bounded body and validation, then
  awaits the service.
- `deleteProjectRegistryEntry` awaits a command whose successful value is `unit`
  and answers 204.
- `health/live` performs no application I/O, but still returns Dream's
  asynchronous response type.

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

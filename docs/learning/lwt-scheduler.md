# How the Lwt Scheduler Handles PostgreSQL Requests

This document explains how the Lwt scheduler works by following a
`POST /api/users` request while the backend communicates with PostgreSQL.

For a general introduction to Lwt and the types used by this project, see
[`lwt.md`](./lwt.md).

## Scheduler overview

The Lwt scheduler is an event loop. At a high level, it repeatedly:

1. Runs callbacks whose inputs are ready.
2. Registers interest in pending I/O, such as readable and writable sockets.
3. Waits for the operating system to report an I/O or timer event.
4. Wakes the affected promises and schedules their continuations.

A simplified model is:

```ocaml
while server_is_running do
  run_ready_callbacks ();

  if no_callback_is_ready () then
    wait_for_io_or_timer_events ();

  wake_promises_for_completed_events ()
done
```

The real implementation is more sophisticated, but this is the right mental
model for application code.

## Cooperative concurrency

Lwt normally runs application callbacks cooperatively on one event-loop thread.
It does not give every HTTP request its own OS thread.

A callback runs until it:

- finishes;
- reaches an asynchronous operation whose promise is sleeping;
- explicitly yields; or
- raises an exception.

When a request waits for PostgreSQL, its workflow yields control instead of
blocking the event-loop thread. Lwt can then advance another request.

```text
Request A: parse -> query PG -> wait -----------------> decode -> respond
Request B:                         parse -> query -> respond
Request C:                                parse -> respond
```

This provides concurrency. It does not automatically provide CPU parallelism.

## The relevant application path

The trace follows `createNote` in the [PostgreSQL starter](../../starter/src/notes.ml):

```ocaml
Endpoint.implement ~auth:writer
  (Spec.post ~tags ~operation_id:"createNote" ~body:note_input_codec
     ~response:(Response.json ~status:`Created note_codec)
     ~security:(Authentication.security writer)
     Route.(root / "notes"))
  create
```

Its handler builds a changeset and inserts it through the `Orest_qb.Database` pool:

```ocaml
let create _writer input =
  Qb.Changeset.for_insert Table.table
  |> changes input |> validated
  |> Database.insert_changeset ~operation:"create_note" database
```

`insert_changeset` waits asynchronously for a pooled connection, runs the `INSERT`
through `Qb_lwt` on a Caqti connection, and returns the connection to the pool. The
effective result type is:

```ocaml
Table.t App_effect.t    (* = (Table.t, App_error.t) result Lwt.t *)
```

The outer `Lwt.t` represents asynchronous completion. The inner `result`
represents database success or failure after the operation completes.

## End-to-end scheduler trace

Consider:

```http
POST /notes
Authorization: Bearer <token>
Content-Type: application/json

{"title":"Groceries","body":"milk, eggs"}
```

### 1. The server accepts the request

The operating system reports that the server's listening socket (`Orest_http_cohttp.serve`) is readable. The
Lwt event loop wakes the server operation waiting to accept a connection.

`cohttp-lwt-unix` parses the HTTP request, and the router selects the compiled account handler.
Conceptually, the handler
has this type:

```ocaml
Http.request -> Http.response Lwt.t
```

Calling the handler gives the server a promise representing the entire remaining
request workflow.

### 2. Reading the request body may put the workflow to sleep

The compiled endpoint reads the body through `Request_body.decode_body`, which
contains:

```ocaml
let* body = read_body ~max_bytes request in
```

If the complete body has not arrived, `read_body ~max_bytes request` returns a
sleeping `(string, Request_error.t) result Lwt.t`. The `let*` attaches a continuation describing what to do after
the body is available.

Conceptually:

```ocaml
Lwt.bind (read_body ~max_bytes request) (fun body ->
  parse_and_continue body)
```

The workflow is now represented as data rather than as a blocked OCaml call
stack:

```text
body promise: Sleeping
continuation: parse body, validate it, then call the service
```

Control returns to the scheduler, which can run another request. When the
client socket becomes readable, the server receives the remaining bytes, resolves
the body promise, and makes its continuation runnable.

### 3. Parsing and validation run synchronously

The scheduler runs the continuation. JSON parsing and field validation operate
on values already in memory:

```ocaml
Yojson.Safe.from_string body
note_input_of_yojson json
validated (changes input (Qb.Changeset.for_insert Table.table))
```

There is no scheduling point inside these ordinary functions. Lwt does not
preempt them halfway through. They run until the code reaches another Lwt
operation or finishes.

### 4. The pool supplies a PostgreSQL connection

The handler's changeset runs through the pool:

```ocaml
Database.insert_changeset ~operation:"create_note" database changeset
```

If a connection is idle, the pool invokes `operation` with it. If every
connection is busy, the pool returns a sleeping promise and records the current
workflow as a waiter.

When another request releases a connection, the pool resolves a waiter's
promise. Its continuation is placed on the runnable queue and later resumes
with that connection.

### 5. Caqti sends PostgreSQL protocol messages

`Qb_lwt` renders the `INSERT ... RETURNING` statement and calls the Caqti
connection's `find` with it:

```ocaml
Db.find request params
```

At a high level, the PostgreSQL driver:

1. Encodes the SQL request and its parameters.
2. Writes PostgreSQL protocol messages to the connection socket.
3. Waits for PostgreSQL's response.
4. Reads and decodes the response messages.
5. Produces a row or a Caqti error.

```text
Orest API                         PostgreSQL
     |                                    |
     |  INSERT and encoded parameters     |
     |----------------------------------->|
     |                                    | execute query
     |                                    | construct result
     |  row/result protocol messages      |
     |<-----------------------------------|
```

### 6. Socket writes can yield

The driver asks the operating system to write the query bytes. Usually the
socket's output buffer accepts them immediately.

If the buffer cannot accept all bytes, the driver arranges to be notified when
the socket becomes writable and returns a sleeping promise:

```text
PostgreSQL write promise: Sleeping
I/O interest: wake it when PG socket fd N is writable
```

The request yields. When the OS later reports that the socket is writable, Lwt
makes the write continuation runnable and the driver sends the remaining data.

### 7. Waiting for PostgreSQL frees the scheduler

After the query has been sent, the driver waits for the PostgreSQL socket to
become readable. Its read promise sleeps:

```text
create response promise
└── waiting for Database.run
    └── waiting for Qb_lwt (create_note)
        └── waiting for Db.find
            └── waiting for PostgreSQL socket readability
```

No code repeatedly polls PostgreSQL, and the event-loop thread is not blocked
inside a socket `read`. The scheduler can run callbacks for other HTTP requests.

Its state might conceptually contain:

```text
Runnable callbacks:
  - parse Request B
  - finish Request C's response

I/O waiters:
  - client socket 8: readable
  - PostgreSQL socket 12: readable
  - listening socket 3: readable

Timers:
  - connection timeout
  - request timeout
```

### 8. The OS reports that the PostgreSQL socket is readable

After PostgreSQL executes the `INSERT`, it sends result messages. The operating
system marks the connection socket readable. The Lwt Unix engine observes this
during I/O polling and wakes the registered read promise:

```text
OS reports fd 12 readable
           |
           v
Lwt wakes PG read promise
           |
           v
PG continuation enters runnable queue
```

The callback is scheduled to run; it does not need a dedicated thread that was
blocked for the duration of the query.

### 9. Reading a response can require several wakeups

A single socket read does not necessarily contain the complete PostgreSQL
response. For example:

```text
First readable event:
  row description and part of a data row

Second readable event:
  rest of the data row, command completion, ready-for-query
```

The driver reads and parses all currently available bytes. If the logical
response is incomplete, it registers another readability wait and yields again:

```text
read available bytes
        |
response complete?
   |             |
   no            yes
   |             |
sleep again      resolve Db.find
```

When complete, `Db.find` resolves to a value resembling:

```ocaml
Ok row
```

or:

```ocaml
Error database_error
```

### 10. `Lwt.map` decodes the row

qb attached a row decoder to the statement:

```ocaml
Lwt.map (Result.map decode_row)
```

When `Db.find` resolves, Lwt runs this transformation. On success it changes
the wire-oriented row into the table's record:

```ocaml
Ok { Table.id = 42; title = "Groceries"; body = "milk, eggs"; created_at = ... }
```

An `Error` remains unchanged. `decode_row` is synchronous and does not introduce
another I/O wait.

### 11. Resolution propagates up the promise chain

Resolving the low-level database promise makes dependent continuations
runnable:

```text
Db.find resolves
     |
     v
Lwt.map decodes the row
     |
     v
Qb_lwt resolves
     |
     v
Database.run receives the result
     |
     +--> returns the connection to the pool
     |
     v
Database.insert_changeset resolves
     |
     v
the handler resumes after `let* result = ...`
```

Returning the connection may simultaneously wake a different request waiting
on the pool.

### 12. The handler constructs the HTTP response

After the handler's promise resolves, the compiled endpoint matches on the inner
`result`:

```ocaml
match result with
| Ok row -> Http.json ~status:`Created (encode note_codec row)
| Error error -> Error_policy.respond_error policy request error
```

A duplicate title arrives as `Error (App_error.Invalid_input ...)` and is answered
`422`; a lost connection is an infrastructure failure and answered `503` or `500`
by the error policy, with the diagnostic logged rather than sent.

The handler returns an `Http.response Lwt.t`. The surrounding CORS middleware
has a continuation waiting for that response:

```ocaml
let cors_middleware inner request =
  let* response = inner request in
  Lwt.return
    (List.fold_left
       (fun response (name, value) -> Http.add_header response name value)
       response cors_headers)
```

Once the handler resolves, the CORS continuation adds headers and resolves the
outer middleware promise.

### 13. Sending the response can yield again

The server writes the `201 Created` response to the client socket. If the OS output
buffer is full, it waits asynchronously for the socket to become writable:

```text
client socket cannot accept more bytes
                 |
                 v
response writer sleeps
                 |
                 v
scheduler advances other requests
                 |
                 v
OS reports socket writable
                 |
                 v
server resumes response writing
```

After all bytes are sent, the request workflow completes.

## Example interleaving of two requests

The scheduler may interleave requests like this:

```text
1.  Run A: request body is incomplete
2.  A sleeps on its client socket

3.  Run B: parse and validate body
4.  B sends a PostgreSQL query
5.  B sleeps on the PostgreSQL socket

6.  A's client socket becomes readable
7.  Run A: finish reading and validating
8.  A sleeps waiting for a pooled connection

9.  B's PostgreSQL socket becomes readable
10. Run B: decode result and release connection
11. Releasing the connection makes A runnable
12. Run B: build and send HTTP response

13. Run A: receive the released connection
14. A sends its PostgreSQL query
15. A sleeps on the PostgreSQL socket
```

Each request is a chain of short callbacks separated by asynchronous waits.

## Conceptual scheduler pseudocode

This is deliberately simplified and is not Lwt's actual implementation:

```ocaml
let runnable_callbacks = Queue.create ()
let io_waiters = Io_table.create ()

let rec event_loop () =
  while not (Queue.is_empty runnable_callbacks) do
    let callback = Queue.take runnable_callbacks in
    callback ()
  done;

  let events = poll_operating_system io_waiters in

  List.iter
    (fun event ->
      let promise = Io_table.find event.fd io_waiters in
      resolve promise event;
      enqueue_continuations runnable_callbacks promise)
    events;

  event_loop ()
```

Likewise, `let*` conceptually registers a continuation rather than repeatedly
checking whether a promise has completed:

```ocaml
let bind promise continuation =
  match promise.state with
  | Returned value ->
      schedule (fun () -> continuation value)
  | Failed exception_ ->
      propagate_failure exception_
  | Sleeping ->
      attach_continuation promise continuation
```

## What blocks the scheduler

Because the system is cooperative, ordinary long-running code can prevent the
event loop from processing ready sockets:

```ocaml
let handler _request =
  perform_cpu_intensive_work_for_10_seconds ();
  Lwt.return (Http.empty `No_Content)
```

During that synchronous computation, Lwt cannot advance PostgreSQL reads, new
HTTP requests, or response writes on the same event-loop thread.

A traditional blocking database client can cause the same problem:

```text
send query
call blocking read
OS thread stops
entire event loop stops
```

The project instead uses `Caqti_lwt.CONNECTION`, which represents database I/O
as promises integrated with Lwt:

```text
send query
register interest in socket readability
yield to scheduler
resume when the OS reports readable data
```

Lwt makes waiting efficient. It does not automatically make CPU-heavy or
blocking code parallel.

## Mental model

The complete PostgreSQL path can be summarized as:

```text
HTTP promise
  -> body-read promise
  -> pool-acquisition promise
  -> PostgreSQL write/read promises
  -> decoded database result
  -> Http response promise
  -> client-socket write promise
```

The scheduler runs the ready portions of these chains, parks portions waiting
for socket events, and resumes them when the operating system reports that
their I/O is ready.

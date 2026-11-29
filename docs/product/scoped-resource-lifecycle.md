# Scoped application resource lifecycle

## Summary

The application owns process-lifetime resources through an explicit
acquire-use-release scope. The first scoped resource is the PostgreSQL
connection pool.

When the process receives `SIGINT` or `SIGTERM`, it now:

1. asks the HTTP server (`Orest_http_cohttp.serve`) to stop accepting new connections;
2. waits for requests already inside the application to finish;
3. drains the PostgreSQL connection pool;
4. exits normally.

The same cleanup runs when server startup fails, the server raises an
unexpected exception, or its Lwt operation is cancelled.

This follows the central idea of ZIO's `Scope`: successful acquisition creates
a cleanup obligation, and the resource cannot leave its scope without that
cleanup being attempted.

## Motivation

A composition root that opens a database pool and never closes it leaves cleanup
to operating-system process termination. That is usually enough to close sockets
eventually, but it does not provide an orderly shutdown or a reusable ownership
convention for other resources.

It becomes more important as the process acquires additional resources such
as:

- outbound HTTP connection pools;
- telemetry exporters;
- message consumers and producers;
- background workers;
- caches with persistence or flush requirements;
- temporary files and operating-system handles.

Every such resource needs a clear owner and a reliable finalizer.

## Lifecycle

The lifecycle of a server built on `orest-web` and `orest-web-qb` is:

```text
Load settings
    |
    v
Acquire database pool
    |
    v
Construct the endpoint list
    |
    v
Install SIGINT and SIGTERM handlers
    |
    v
Run HTTP server (Server.run)
    |
    | shutdown signal or server termination
    v
Stop accepting new connections
    |
    v
Wait for in-flight requests
    |
    v
Drain database pool
    |
    v
Exit
```

The ordering is deliberate. Draining the pool before active requests complete
could close or reject database work that those requests still need.

## Scoped resource abstraction

The reusable abstraction lives in
`support/lifecycle/scoped_resource.{ml,mli}`:

```ocaml
type ('resource, 'error) t

val make :
  acquire:(unit -> ('resource, 'error) result Lwt.t) ->
  release:('resource -> unit Lwt.t) ->
  ('resource, 'error) t

val use :
  ('resource, 'error) t ->
  ('resource -> ('value, 'error) result Lwt.t) ->
  ('value, 'error) result Lwt.t
```

`make` pairs acquisition and release. `use` acquires the resource, supplies it
to an operation, and guarantees that the release action runs afterward.

Conceptually:

```ocaml
let use resource operation =
  let* acquired = resource.acquire () in
  match acquired with
  | Error error ->
      Lwt.return (Error error)
  | Ok value ->
      Lwt.finalize
        (fun () -> operation value)
        (fun () -> resource.release value)
```

The acquisition function returns a typed result. If acquisition fails, there
is no resource to release, so the error is returned directly. Once acquisition
succeeds, `Lwt.finalize` associates the value with its finalizer.

## Cleanup guarantees

After successful acquisition, release is attempted when the use operation:

- succeeds with `Ok value`;
- finishes with `Error error`;
- raises an exception through Lwt;
- is cancelled.

Release is not called when acquisition returns an error because no complete
resource was produced.

The abstraction intentionally does not convert exceptions or cancellation
into its typed error channel:

```text
Expected acquisition/use failure   Error error
Unexpected defect                  Failed Lwt promise
Cancellation                       Cancelled Lwt promise
```

This keeps operational failures, programming defects, and cancellation
semantically distinct.

If a release action itself raises, standard `Lwt.finalize` behavior applies:
the finalizer failure becomes the failure observed by the caller. Release
functions should therefore be safe to call once and should report failures
with enough context for operational diagnosis.

## Database resource

The [PostgreSQL starter](../../starter/bin/main.ml) brackets its pool with a plain
`Lwt.finalize` around `Server.run`. With more than one resource, describe each as a
`Scoped_resource`. The database pool:

```ocaml
let database_resource database_url =
  Scoped_resource.make
    ~acquire:(fun () ->
      Database.connect_uri database_url |> Lwt.return)
    ~release:Database.close
```

The whole running application is the use phase:

```ocaml
Scoped_resource.use (database_resource database_url) (fun database ->
  let+ () = Server.run ~title:"Notes API" settings (Notes.endpoints ~token database) in
  Ok ())
```

`Server.run` installs the `SIGINT`/`SIGTERM` handlers itself (`Signals.with_stop`)
and returns once the server has stopped and drained. Endpoint construction happens
within the database scope, so nothing that uses the pool can outlive it. A failed
`Database.connect_uri` stays in the typed `App_error.t` channel until the outermost
executable boundary decides how to terminate the process.

## HTTP server lifecycle

`Server.run` returns an Lwt promise rather than owning the Lwt main loop, which
allows the server to participate in the same resource scope as the database and
lets the composition root control cleanup ordering.

The wire server receives an explicit stop promise:

```ocaml
Orest_http_cohttp.serve
  ~reuse_port
  ~interface:settings.interface
  ~port:settings.port
  ~stop
  handler
```

`Signals.with_stop` installs Lwt handlers for:

- `SIGINT`, normally produced by Ctrl+C;
- `SIGTERM`, normally used by service managers and container orchestrators.

The first signal resolves the stop promise. Duplicate signals do not attempt
to resolve it a second time. Signal handlers are removed when the server scope
finishes.

## In-flight request draining

The stop promise stops the listener, but requests that already entered the
application may still be running. `Server_shutdown` tracks those requests.

The tracking middleware wraps the complete application handler:

```ocaml
Server_shutdown.middleware shutdown
@@ Request_id.correlate
@@ Request_telemetry.middleware ~telemetry
@@ Cors.middleware ~allow_origin ~cors
@@ Security_headers.middleware settings.security_headers
@@ strip_head_body @@ log @@ compress @@ conditional (* private to Server.handler *)
@@ Request_deadline.middleware ~respond ~request_timeout_seconds
@@ Error_policy.guard policy ~component:"server" ~operation:"middleware"
@@ with_body_limit max_bytes (* private to Server.handler *)
@@ with_idempotency idempotency (* private to Server.handler *)
@@ apply_middleware middleware
@@ Router.router ~not_found ~method_not_allowed ~head_falls_back_to_get:true routes
```

For every request, it:

1. increments the active request count before calling the handler;
2. runs the handler;
3. decrements the count in `Lwt.finalize`, including after exceptions or
   cancellation;
4. resolves the drained promise when shutdown has begun and the count reaches
   zero.

The server use phase is finalized as follows:

```ocaml
Lwt.finalize
  (fun () -> Orest_http_cohttp.serve ~reuse_port ~interface ~port ~stop handler)
  (fun () ->
    Server_shutdown.begin_shutdown shutdown;
    Server_shutdown.await_drained_within
      ~timeout:settings.shutdown_timeout_seconds shutdown
    (* `Drained, or `Timed_out with a warning naming the active count *))
```

Consequently, the database resource is released only after the server has
stopped listening and `Server_shutdown` has either observed no active
application requests or waited `SHUTDOWN_TIMEOUT_SECONDS` (default 30).

## Failure paths

### Database acquisition failure

```text
Database.connect_uri -> Error
    |
    v
Skip server construction and use
    |
    v
Skip Database.close because acquisition did not succeed
    |
    v
Report startup failure at the executable boundary
```

### Server startup failure

For example, if the configured port cannot be bound:

```text
Database acquired
    |
    v
Orest_http_cohttp.serve raises
    |
    v
Begin request draining
    |
    v
Database.close runs
    |
    v
Original server exception propagates
```

### Request failure

A request exception does not prevent the request counter from being
decremented because the tracking middleware uses `Lwt.finalize`.

### Cancellation

Cancellation of the scoped application triggers the same nested finalizers:

```text
Cancel application
    |
    v
Stop/drain server finalizer
    |
    v
Database finalizer
    |
    v
Cancellation continues to caller
```

## Adding another process-lifetime resource

Describe the resource by pairing acquisition with release:

```ocaml
let telemetry_resource config =
  Scoped_resource.make
    ~acquire:(fun () -> Telemetry.start config)
    ~release:Telemetry.stop
```

Then nest it according to its dependency and desired release order:

```ocaml
Scoped_resource.use database_resource (fun database ->
  Scoped_resource.use telemetry_resource (fun telemetry ->
    run_application ~database ~telemetry))
```

Finalizers run from the inside out:

```text
Acquire database
Acquire telemetry
Run application
Release telemetry
Release database
```

If telemetry needs the database during its own shutdown, reverse the nesting
so the database outlives it. Resource nesting should express real lifetime
dependencies rather than arbitrary construction order.

## Adding a request-scoped resource

`Scoped_resource` can also bracket a resource used by one request or one use
case:

```ocaml
Scoped_resource.use temporary_file_resource (fun file ->
  render_export file)
```

Do not put request-specific resources in the process composition root. Use the
narrowest scope that covers every operation needing the resource.

Database connections remain managed per call by `Database.run` and transactions
by `Database.transaction` and `Database.with_transaction`; the process-level scope owns the
pool, not each checked-out connection.

## Testing

`test/scoped_resource_test.ml` verifies:

- acquire, use, and release ordering after success;
- release after a typed error;
- release after an exception;
- release after cancellation;
- no release after failed acquisition.

`orest-web/test/server_shutdown_test.ml` verifies:

- shutdown waits while a tracked request is active;
- shutdown finishes after that request completes;
- shutdown finishes immediately when there are no active requests.

These are semantic tests. They protect the lifecycle guarantees even if the
implementation is later generalized or moved.

The regular verification commands remain:

```sh
dune build @all
dune runtest
```

## Operational considerations

### Long-running requests

Graceful shutdown waits for active requests, but not without a deadline. `Server.run`
uses `Server_shutdown.await_drained_within` with the settings'
`shutdown_timeout_seconds` (default 30). When the deadline passes it logs a
warning with the number of requests still active and continues releasing
resources. Those requests are abandoned rather than cancelled: their next
database operation fails once the pool has drained, and the connection is
closed when the process exits.

The guarantee is therefore "active requests have up to the configured grace
period to finish", not "active requests finish". Deployments that need the
stronger guarantee should raise the timeout and ensure their orchestrator's
termination grace period exceeds it.

### Readiness during shutdown

The listener currently stops as soon as the stop promise resolves. In an
orchestrated deployment, traffic should normally be removed before sending
`SIGTERM`. If a future platform requires a readiness-drain delay, add an
explicit lifecycle state so readiness fails before the listener is stopped.

### Finalizer observability

Future process resources should log acquisition and release failures with
resource names and structured context. A finalizer failure is operationally
important because it can indicate lost buffered data or incomplete shutdown.

## Design rules

- Every acquired process resource has one clear owner.
- Pair acquisition and release in the same resource definition.
- Enter the scope before constructing consumers of the resource.
- Do not allow consumers to outlive the resource they use.
- Release dependent resources before their dependencies.
- Keep expected failures, exceptions, and cancellation distinct.
- Use `Lwt.finalize` for cleanup across every completion path.
- Wait for active request use before releasing shared infrastructure.
- Add shutdown deadlines only as explicit operational policy.
- Test lifecycle semantics independently from concrete infrastructure.

## Related documentation

- [Ports and infrastructure adapters](ports-and-adapters.md)
- [Setup and local development](setup.md)

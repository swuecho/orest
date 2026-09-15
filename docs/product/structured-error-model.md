# Structured application error model

## Summary

The application distinguishes four outcome classes:

```text
Expected domain failure       App_error variants such as Conflict or Not_found
Infrastructure failure        App_error.Infrastructure_failure
Unexpected defect             Failed Lwt promise with its exception/backtrace
Cancellation                  Lwt.Canceled
```

This follows ZIO's separation of typed failures, defects, and interruption
without implementing ZIO's complete `Cause` data structure.

The structured infrastructure channel replaces the previous
`Repository_failure of string`. Database failures now retain a stable kind,
component, operation name, and private diagnostic. HTTP renderers select a
status from the stable kind and never include the diagnostic in the response.

## Error types

The infrastructure classification is defined in `App_error`:

```ocaml
type infrastructure_failure_kind =
  | Unavailable
  | Timeout
  | Constraint_violation of string option
  | Unexpected

type infrastructure_failure = private {
  component : string;
  operation : string;
  kind : infrastructure_failure_kind;
  diagnostic : string;
}
```

The fields have separate purposes:

- `component` identifies the external system, currently `postgresql`.
- `operation` is a stable application-owned name such as `articles.list`.
- `kind` is safe for program decisions, HTTP statuses, metrics, and policies.
- `diagnostic` contains the detailed driver explanation for server-side logs.

The failure record is private outside `App_error`. Callers create one through:

```ocaml
App_error.infrastructure_failure
  ~component:"postgresql"
  ~operation:"articles.list"
  ~kind:App_error.Unavailable
  ~diagnostic
```

## Application-defined errors

Not every failure fits the shared constructors. An application can name its
own error with `App_error.application` and choose the HTTP status its name
produces through an immutable registry value:

```ocaml
let registry =
  Error_policy.empty_registry
  |> Error_policy.register ~name:"workspace_quota_exceeded"
       ~status:`Payment_Required ~description:"Workspace quota exceeded"

let policy =
  Endpoint.json_policy ~registry ~schema:My_error_dto.schema
    ~error_body:My_http.error_body ~request_error_body:My_http.request_error_body ()

let no_room =
  App_error.application ~name:"workspace_quota_exceeded"
    ~message:"the workspace has no room for another entry"
```

The registry is built before endpoints are compiled and passed to each policy,
so the registered status appears in the generated OpenAPI document. It is a
value, not process-global state: two APIs in one process cannot observe each
other's registrations. The `Error_policy` status catalogues are single-case
tables: the description documented in OpenAPI and the status `status_of_error`
answers with come from one value, so a new `App_error` constructor cannot
update one without the other. An unregistered name is treated as `Unexpected`
(500); the framework's `error_message` returns the application message, and the
default body renders it under `error`.

## PostgreSQL classification

`Postgres_error.to_app_error` translates a `Caqti_error.t` at the database
boundary. It uses Caqti's portable causes and PostgreSQL SQLSTATE metadata.

The current rules include:

```text
Connection establishment failure            Unavailable
SQLSTATE class 08 (connection exception)     Unavailable
PostgreSQL shutdown SQLSTATEs                 Unavailable
Insufficient database resources              Unavailable
SQLSTATE 57014 (statement cancellation)       Timeout
Integrity constraint violation               Constraint_violation
Encoding, decoding, configuration, or
unclassified database failure                Unexpected
```

The classifier retains the database diagnostic but does not use diagnostic
text to select an HTTP status. Constraint-name extraction is limited to
identifying a specific declared database constraint after Caqti has already
classified the error as an integrity violation.

## Operation names

Generated query descriptors carry their SQL-declared operation name:

```ocaml
Database.execute database Queries.ListArticles.query params
```

Transactions name the primary generated query because they run a callback that
may execute several queries on the same connection:

```ocaml
Database.with_transaction
  ~operation:Queries.CreateArticle.operation
  database
  execute
```

Operation names are stable identifiers, not human-readable log messages.
Query operations come from declarations such as `-- name: ListArticles :many`.
Infrastructure operations that have no SQL declaration remain explicit; for
example:

- `database.connect`
- `database.readiness`

Do not include user values, identifiers, SQL, or secrets in an operation name.

## Constraint violations and domain conflicts

Database constraints are authoritative under concurrency. Application
pre-checks can improve normal feedback, but two concurrent requests may both
pass a pre-check before one insert violates a unique constraint.

Repositories translate known constraint names into domain conflicts:

```text
app_users_email_key       Conflict "email"
app_users_username_key    Conflict "username"
articles_slug_key         Conflict "slug"
```

The translation is explicit at the repository boundary:

```ocaml
Postgres_error.known_conflict
  ~constraints:[
    ("app_users_email_key", "email");
    ("app_users_username_key", "username");
  ]
  error
```

An unknown constraint is not guessed. It remains a structured infrastructure
failure and produces an internal-server response until deliberately mapped.

When adding a database constraint that represents a public domain conflict:

1. give the constraint a stable explicit name in the migration;
2. add its mapping to the owning PostgreSQL repository;
3. add a classification or integration test;
4. keep the mapping out of application services and HTTP controllers.

## HTTP mapping

Every feature boundary applies the same status policy. It is implemented once, in
`Error_policy.status_of_error` and `Error_policy.status_of_request_error`; an API
supplies only a body renderer to `Error_policy.error_responder` and
`Error_policy.request_error_responder`, which also perform the
infrastructure-failure logging described below.

```text
Invalid_input           422 Unprocessable Content
Missing_token           401 Unauthorized
Unauthorized            401 Unauthorized
Invalid_credentials     401 Unauthorized
Forbidden               403 Forbidden
Not_found               404 Not Found
Method_not_allowed      405 Method Not Allowed   (server router fallback)
```

Infrastructure failure kinds map as follows:

```text
Unavailable             503 Service Unavailable
Timeout                 503 Service Unavailable
Constraint_violation    500 Internal Server Error when not mapped by repository
Unexpected              500 Internal Server Error
Conflict                409 Conflict
```

The OpenAPI standard error responses include both 500 and 503.

Client responses contain only a generic server message. For example:

```json
{
  "error": "internal server error",
  "code": "internal_error"
}
```

A custom renderer may use a different envelope. It also contains only the generic
message.

## Machine-readable error codes

Every default error body carries a stable `code` next to the readable `error`
summary and, for validation failures, the structured `details`:

```json
{
  "error": "id is invalid",
  "code": "invalid_input",
  "details": [{ "field": "id", "message": "is invalid" }]
}
```

The code is derived from the error constructor, never from diagnostic text, so a
client can branch on it without matching message strings. The framework codes are:

```text
invalid_input          422
unauthorized           401  (Missing_token, Unauthorized, Invalid_credentials)
forbidden              403
conflict               409
not_found              404
method_not_allowed     405  (server router fallback)
too_many_requests      429  (rate limiter)
unavailable            503  (Unavailable, Timeout)
internal_error         500  (Constraint_violation, Unexpected, unregistered application error)
malformed_body         400
payload_too_large      413
unsupported_media_type 415
```

A registered application error uses its registered name as its code; an
unregistered name is answered as `internal_error` to match its status. The
`ErrorMessage` OpenAPI component enumerates every code a policy can produce, so a
generated client receives a union it can switch on exhaustively. A custom error
body keeps its own shape and codes; pass `Error_policy.error_schema_for ~registry`
(or a matching schema) so the document still agrees with the renderer.

The following values must never be copied into a client response:

- `diagnostic`;
- SQL or query parameters;
- connection URIs;
- database constraint details that are not explicitly mapped;
- exception messages or backtraces.

## Logging

Infrastructure failures are logged at the HTTP or executable boundary with:

- component;
- operation;
- stable failure-kind name;
- diagnostic.

The log shape is conceptually:

```text
[<request id>] postgresql operation articles.list failed (unavailable): <diagnostic>
```

The request id comes from the `X-Request-Id` header when the client sends a
short printable token, and is generated otherwise. The same id is returned in
the response's `X-Request-Id` header, including on router 404s and error
responses, so a client report can be matched to the diagnostic in the log.

Caqti redacts passwords when formatting connection URIs. Tests verify that a
database password does not survive into the captured diagnostic.

Diagnostics are logged once at the outer boundary. Application services should
normally propagate `App_error.t` without logging it again.

## Defects and cancellation

The database classifier translates values returned through Caqti's typed error
channel. It does not install a broad exception handler around application code.

Therefore:

- an unexpected OCaml exception remains a failed Lwt promise;
- its backtrace remains available to Dream's outer error handling;
- `Lwt.Canceled` remains cancellation;
- neither is rewritten as `Infrastructure_failure`.

This distinction is important for correctness. Retrying an unavailable
database operation may be reasonable; retrying an arbitrary defect or ignoring
cancellation is not.

## Resilience

`App_effect` bounds a computation without changing the error model:

- `App_effect.timeout ?sleep seconds computation` fails with an
  `Infrastructure_failure` of kind `Timeout` when the computation does not
  settle in time, cancelling it. That cancellation follows the normal path, so a
  query interrupted at the deadline surfaces as `Lwt.Canceled` inside the
  operation.
- `App_effect.retry ?schedule ?sleep computation` reruns a thunk after a
  `retryable` failure. Only `Unavailable` and `Timeout` are retryable;
  `Constraint_violation`, `Unexpected`, and expected application errors return
  unchanged, so a conflict or a validation failure is never retried.

`App_effect.schedule` describes the exponential backoff and validates its
inputs. Both combinators accept `?sleep`, so tests inject a no-op or a
controllable clock; the default is `Lwt_unix.sleep`.

Retrying a write is only safe when the operation is idempotent (for example
keyed by an `Idempotency-Key`); a retry of a request that may already have
committed can duplicate it. Retry reads and readiness checks by default and
treat writes as a deliberate decision.

### Database statement timeout

`DATABASE_STATEMENT_TIMEOUT_MS` (default `0`, disabled) is applied as
`SET statement_timeout` on every new pooled connection by
`Database.connect_uri ~statement_timeout_ms`. This bounds statements
server-side: PostgreSQL aborts a slow query and returns SQLSTATE 57014, which
`Postgres_error` classifies as `Timeout`. That is preferable to wrapping a query
in `App_effect.timeout`, because cancelling a client promise can leave a pooled
connection in an unknown state, whereas a server-side abort returns a normal
error on a healthy connection. A statement that times out is `retryable`, so an
idempotent read can be wrapped in `App_effect.retry`.

## Startup and readiness

Database connection acquisition uses the same structured model with operation
`database.connect`. The executable renders the complete diagnostic because it
is an operator-facing process failure rather than an HTTP response.

Readiness uses operation `database.readiness`. Any readiness error returns 503
and an opaque `down` response while logging the structured failure. The probe is a
read, so it is retried: each attempt is bounded by a timeout (2 seconds by
default) and a transient `Unavailable`/`Timeout` failure is retried once with a
short backoff. A momentary database blip therefore does not flap the probe, and a
hung connection cannot hang it. `Database.readiness ?timeout ?attempts` tunes
both bounds.

## Testing

`test/error_model_test.ml` verifies:

- connection failures classify as `Unavailable`;
- SQLSTATE 57014 classifies as `Timeout`;
- unique violations retain their constraint name;
- known constraints map to domain conflicts;
- unknown PostgreSQL failures classify as `Unexpected`;
- generic HTTP responses use 503 or 500 according to the stable kind;
- all feature responses use the same policy;
- diagnostics are absent from response bodies;
- Caqti-formatted connection diagnostics redact passwords.

The PostgreSQL integration workflow validates the migration and seed scripts
against a real database.

## Extension rules

### Adding another infrastructure component

Use the same `Infrastructure_failure` type with a different stable component:

```ocaml
App_error.infrastructure_failure
  ~component:"email"
  ~operation:"email.send_verification"
  ~kind:App_error.Unavailable
  ~diagnostic
```

Keep component-specific exception and protocol classification in that
component's adapter, next to the external dependency.

### Adding a new failure kind

Add a kind only when callers need a distinct policy. A new log label alone is
not sufficient justification. A new kind requires updates to:

1. `App_error.infrastructure_failure_kind`;
2. `App_error.infrastructure_kind_name`;
3. both HTTP renderers;
4. readiness handling if relevant;
5. classification and redaction tests;
6. OpenAPI responses if it changes public status codes.

### Adding retry

Future retry logic should inspect only stable kinds. An initial safe policy
could consider `Unavailable` and `Timeout`, but only for operations known to be
idempotent. It must not parse `diagnostic` and must not retry `Unexpected`,
constraint failures, defects, or cancellation.

## Design rules

- Classify external failures at the adapter boundary.
- Use stable operation names for every external call.
- Keep driver diagnostics for logs, never client decisions.
- Never parse arbitrary diagnostic text to choose HTTP status.
- Translate only known database constraints into domain conflicts.
- Let unknown constraints fail safely as internal errors.
- Preserve exceptions and cancellation outside the typed error channel.
- Log infrastructure failures once at an outer boundary.
- Base metrics, retry, and alerting on component, operation, and kind.
- Test diagnostic redaction as part of the public API contract.

## Related documentation

- [Ports and infrastructure adapters](ports-and-adapters.md)
- [Scoped application resource lifecycle](scoped-resource-lifecycle.md)

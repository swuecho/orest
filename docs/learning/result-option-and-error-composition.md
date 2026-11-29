# Result, option, and error composition

OCaml makes failure visible in types. The challenge is not constructing an
`Error`; it is composing several computations without losing the distinction
between absence, expected failure, asynchronous failure, and programmer bugs.

This chapter builds that model from ordinary `option` and `result` values to
the application's `('a, App_error.t) result Lwt.t` effect.

## Learning objectives

After this chapter, you should be able to:

- choose between `option`, `result`, and exceptions;
- compose `result` values with `map`, `bind`, `map_error`, and binding operators;
- move deliberately between synchronous and asynchronous result types;
- distinguish fail-fast sequencing from error accumulation;
- preserve useful error context while keeping diagnostics inside their boundary;
- read and extend this repository's `App_effect` code without confusing its two
  layers.

## Prerequisites

Be comfortable with ordinary variants, pattern matching, functions, and the
idea that `'a` is a type parameter. Read [Lwt](lwt.md) after the synchronous
sections if promises are new to you.

## Three different meanings of failure

Consider a user lookup:

```ocaml
val find_user : Email.t -> (user option, database_error) result
```

This one type represents three outcomes:

- `Ok (Some user)` means the query succeeded and found a user.
- `Ok None` means the query succeeded and no matching user exists.
- `Error database_error` means the query itself failed.

Absence and failure are not interchangeable. Turning `None` into a database
error would blame infrastructure for a valid query result. Turning a database
error into `None` would hide an outage as if the user simply did not exist.

Use this selection rule:

- Use `option` when absence is an ordinary, explanation-free outcome.
- Use `result` when the caller needs to know why the operation failed.
- Use an exception for broken invariants, programmer mistakes, or an API that
  can only report failure through exceptions.

At an external boundary, catch narrowly and convert only the exceptions you
understand. Do not wrap an entire request in `try ... with _`; that turns bugs
into misleading application errors.

## Transforming success with `Result.map`

`Result.map` changes only the successful value:

```ocaml
let normalize_username raw =
  Username.parse raw |> Result.map Username.to_string
```

Its essential behavior is:

```ocaml
let map f = function
  | Ok value -> Ok (f value)
  | Error error -> Error error
```

Use `map` when the next step cannot fail in the same computation. If `parse`
returns `Ok username`, conversion runs. If parsing fails, the existing error
passes through unchanged.

## Sequencing failure with `Result.bind`

`Result.bind` continues with a function that may itself fail:

```ocaml
let create_slug raw =
  Result.bind (Article_title.parse raw) (fun title ->
      Slug.parse (Article_title.to_string title))
```

Conceptually:

```ocaml
let bind result continue =
  match result with
  | Ok value -> continue value
  | Error error -> Error error
```

The first `Error` stops the sequence. This is fail-fast composition.

## Changing the error with `Result.map_error`

A lower layer should not force every caller to understand its error type.
`Result.map_error` translates failure while leaving success untouched:

```ocaml
let parse_email raw =
  Email.parse raw
  |> Result.map_error (fun message ->
         App_error.invalid "email" message)
```

The database adapter applies the same principle at a larger boundary. In
[`database.ml`](../../support/orest_qb/database.ml), Caqti errors are mapped
to the application's structured error type:

```ocaml
let map_result ~operation result =
  Result.map_error
    (fun error -> Postgres_error.to_app_error ~operation error)
    result
```

Translate errors where one abstraction meets another. Avoid repeatedly
wrapping the same error at arbitrary call sites; that produces noisy types and
duplicated messages.

## Binding operators are ordinary functions

OCaml lets a module define operators such as `let*` and `let+`. They do not add
a new kind of control flow; they give `bind` and `map` expression syntax.

```ocaml
let decode_user row =
  let open Result.Syntax in
  let* email = Email.parse row.email in
  let+ username = Username.parse row.username in
  { email; username }
```

Read it mechanically:

1. Evaluate `Email.parse row.email`.
2. On `Error`, return that error immediately.
3. On `Ok email`, evaluate `Username.parse row.username`.
4. On success, map the final function over the username result.

The final `let+` signals that the body itself is pure. Use `let*` when the body
returns another value in the same effect.

Opening syntax locally makes the active effect visible:

```ocaml
let decode row =
  let open Result.Syntax in
  (* let* means Result.bind in this scope. *)
  ...
```

This matters because `Result.Syntax`, `Lwt.Syntax`, `Lwt_result.Syntax`, and
`App_effect.Syntax` can all define operators with the same spelling.

## Independent computations and `and+`

Applicative operators describe computations whose results are combined:

```ocaml
let open Result.Syntax in
let+ title = Article_title.parse raw_title
and+ body = Article_body.parse raw_body in
{ title; body }
```

Do not infer error accumulation merely from `and+`. The behavior depends on
the operator implementation. Standard `Result.Syntax` is still fail-fast: if
both fields are invalid, it returns one error.

This repository's DTO validators open `Validation.Syntax` instead, whose `and+`
concatenates the error lists, so a body with several invalid fields reports every
one. A check that must pass before the others mean anything (a patch that sets no
field at all) stays sequential with `Result.bind`. Individual validation helpers may
also collect several predicate errors for one field; that is a separate policy.

## Fail-fast versus error accumulation

Fail-fast sequencing is appropriate when:

- later work depends on an earlier value;
- an infrastructure operation has failed;
- continuing would be expensive or unsafe;
- one error is sufficient for the caller to act.

Validation often benefits from accumulation so a client can fix several
independent fields in one response. An accumulating result can still use
`result`; it needs a different combining operation:

```ocaml
type validation_error = { field : string; message : string }
type 'a validation = ('a, validation_error list) result

let both left right =
  match (left, right) with
  | Ok left, Ok right -> Ok (left, right)
  | Error errors, Ok _ | Ok _, Error errors -> Error errors
  | Error left_errors, Error right_errors ->
      Error (left_errors @ right_errors)
```

This `both` can report failures from both independent inputs. It cannot replace
`bind`: when the second validation requires the successful value of the first,
there is nothing meaningful to run after the first fails.

A useful design is therefore:

- applicative combination for independent input fields;
- monadic `bind` for dependent checks and application workflows.

## Moving between `option` and `result`

Convert absence into a domain error only when the current use case assigns it
that meaning:

```ocaml
let require resource = function
  | Some value -> Ok value
  | None -> Error (App_error.Not_found resource)
```

That is exactly the role of a small `require` helper in an application's service
layer (an illustration; orest does not ship one).
The repository keeps database lookup ports honest by returning an option, then
lets the application service decide whether absence means “not found,” a
conflict, or something else.

The reverse conversion discards information:

```ocaml
let to_option = function
  | Ok value -> Some value
  | Error _ -> None
```

Only do this when the reason truly does not matter. Never use it on an
infrastructure result merely to simplify a type.

Useful standard conversions include:

```ocaml
Option.to_result ~none:App_error.Unauthorized maybe_user
Result.to_option parsed_value
```

## Adding the asynchronous layer

Once an operation waits for PostgreSQL or the network, the result becomes a
value delivered by a promise:

```ocaml
('a, App_error.t) result Lwt.t
```

Read from the outside inward:

1. `Lwt.t` says the computation may complete later.
2. `result` says completion can be `Ok` or `Error`.
3. `'a` is the successful value.
4. `App_error.t` is the expected application failure.

These two layers have different failure channels. A resolved
`Lwt.return (Error error)` is an expected typed failure. A rejected Lwt promise
contains an exception. Application errors should normally use the first
channel; unexpected exceptions must not be disguised automatically as ordinary
domain failures.

## `result Lwt.t` and `Lwt_result.t`

The types have the same shape:

```ocaml
('a, 'error) result Lwt.t
('a, 'error) Lwt_result.t
```

`Lwt_result` is primarily a module of constructors and combinators for that
shape. The repository uses both a generic `Lwt_result.Syntax` at HTTP decoding
boundaries and a project-specific `App_effect` in application services.

Choose based on the contract you want:

- Use `Lwt_result` for a locally scoped asynchronous result with its own error
  type.
- Use `App_effect` when the computation belongs to the application layer and
  must use `App_error.t` consistently.

Do not confuse these shapes:

```ocaml
('a, 'error) result Lwt.t  (* asynchronous operation with expected failure *)
('a Lwt.t, 'error) result  (* synchronous choice that may return a promise *)
```

The second cannot represent an asynchronously discovered typed error without
placing another result inside the promise.

## How `App_effect` composes both layers

[`App_effect`](../../support/app_kernel/app_effect.ml) fixes the error type:

```ocaml
type 'a t = ('a, App_error.t) result Lwt.t
```

Its constructors lift values into the combined type:

```ocaml
let return value = Lwt.return (Ok value)
let fail error = Lwt.return (Error error)
let of_result result = Lwt.return result
```

Its `bind` awaits the promise, then inspects the result:

```ocaml
let bind computation continue =
  Lwt.bind computation (function
    | Ok value -> continue value
    | Error _ as error -> Lwt.return error)
```

An application service can therefore read like direct code:

```ocaml
let open App_effect.Syntax in
let* found = users.by_email email in
match found with
| None -> App_effect.fail App_error.Invalid_credentials
| Some user -> App_effect.return user
```

The operator performs two actions: it waits for the Lwt promise and propagates
an `App_error.t` without running the continuation.

### A subtle point about `both`

The project's current `App_effect.both` is implemented with `bind` followed by
`map`. It awaits and checks the left result before it observes the right result.
However, Lwt promises are eager: both arguments are evaluated before `both` is
called, so the right-hand operation may already have started. If the left side
fails, the right promise can still have performed effects even though its result
is ignored.

The operator therefore provides neither strict sequential-start semantics nor
a policy for combining two failures. Operator names do not guarantee evaluation
strategy; read the implementation before using `and*` as a concurrency
primitive.

## Crossing error boundaries

Each layer should expose errors meaningful to its caller:

```text
Caqti/PostgreSQL error
        ↓ classify and attach operation
App_error.Infrastructure_failure
        ↓ log private diagnostic, select status
generic HTTP error response
```

[`postgres_error.ml`](../../support/orest_qb/postgres_error.ml) classifies
driver failures and retains diagnostic context. The endpoint's
[error policy](../../orest-web/error_policy.ml) logs that diagnostic server-side but returns only `internal server error` to
the client.

This preserves two kinds of context:

- operational context for maintainers: component, operation, category, and
  driver diagnostic;
- safe context for clients: status and a stable public message.

Do not build client messages by concatenating database or exception text.
Diagnostics may contain SQL, schema details, connection data, or user input.

## Closed and extensible error types

The application uses a closed ordinary variant:

```ocaml
type t =
  | Invalid_input of validation_error list
  | Unauthorized
  | Conflict of string
  | Not_found of string
  | Infrastructure_failure of infrastructure_failure
  | ...
```

Advantages:

- handlers can match exhaustively;
- the compiler identifies every place affected by a new case;
- the HTTP policy remains centralized.

The trade-off is coupling: every feature shares the same error vocabulary.
Polymorphic variants or extensible variants can allow open composition, but
they make exhaustive interpretation and public API stability harder.

Prefer a closed error type when one application owns the complete policy.
Consider open error sets when independently developed libraries must compose
without editing a central definition.

## Exceptions: catch narrowly and translate once

Some libraries raise exceptions for malformed input or operating-system
failure. Catch the documented exception at the boundary:

```ocaml
let parse_json body =
  try Ok (Yojson.Safe.from_string body) with
  | Yojson.Json_error message ->
      Error (Request_error.Malformed_body message)
```

For asynchronous exceptions, use `Lwt.catch` at the narrow operation that can
raise:

```ocaml
let protected_read read =
  Lwt.catch
    (fun () -> Lwt.map Result.ok (read ()))
    (function
      | Unix.Unix_error _ as error ->
          Lwt.return (Error (classify_unix_error error))
      | exception_ -> Lwt.fail exception_)
```

The final branch re-raises exceptions that the boundary does not know how to
classify. This preserves programming failures and cancellation semantics.

Avoid:

```ocaml
try Ok (operation ()) with _ -> Error App_error.Unexpected
```

It catches cancellation, resource exhaustion, assertion failures, and bugs,
then falsely presents them as one expected outcome.

## Common mistakes

### Flattening absence and failure

Returning `None` for a failed database lookup prevents callers from
distinguishing “missing” from “database unavailable.” Preserve the outer
`result`.

### Mapping the wrong layer

`Lwt.map` transforms the value delivered later. `Result.map` transforms the
success branch inside that value. For `result Lwt.t`, transforming the success
normally requires both:

```ocaml
Lwt.map (Result.map transform) computation
```

### Using `let*` without knowing which syntax is open

When code mixes effects, qualify functions or open syntax in the smallest
possible scope.

### Assuming `and+` accumulates errors

Accumulation requires an explicit combining policy. Standard `Result.Syntax`
does not concatenate error lists automatically.

### Logging too early or too often

Prefer enriching a structured error at a boundary and logging once where the
request is converted to a response. Repeated logging produces duplicates and
can expose sensitive details.

### Catching all exceptions

Translate documented boundary exceptions. Let unknown exceptions remain
exceptions so supervision, logging, and tests can reveal the bug.

## Design checklist

When adding a fallible operation, ask:

1. Is absence normal, or does the caller need an explanation?
2. Is the operation synchronous or asynchronous?
3. Which layer owns the error vocabulary?
4. Where should a lower-level error be translated?
5. Does the workflow need fail-fast sequencing or independent accumulation?
6. Which diagnostics are safe to expose outside the process?
7. Which documented exceptions must be caught?
8. Does `let*` refer to the intended effect in this scope?

## Exercises

1. Rewrite a nested `match` over two `result` values using
   `Result.Syntax`. Use `let+` for the final pure construction.
2. Change an `option` lookup into a `Not_found` application error using
   `Application_result.require`.
3. Implement an accumulating `both` for `Validation.error list` and test the
   case where both inputs fail.
4. Write `App_effect.of_option : error:App_error.t -> 'a option -> 'a
   App_effect.t`.
5. Trace the type after every line of `Database.execute_one`, distinguishing
   the Lwt layer from the result layer.
6. Demonstrate with a test that the right argument to `App_effect.both` can
   start before the left promise resolves. Then state how a purpose-built
   parallel combinator should handle two failures.
7. Add a fictional database error containing sensitive SQL and verify that the
   HTTP response does not expose its diagnostic.

## Knowledge check

- Why is `user option` different from `(user, error) result`?
- When should `map` be used instead of `bind`?
- What information is lost by `Result.to_option`?
- Does standard `Result.Syntax.and+` accumulate a list of errors?
- What are the two failure channels of `('a, 'error) result Lwt.t`?
- Why does `App_effect.bind` need both `Lwt.bind` and pattern matching?
- Where should a Caqti error become an `App_error.t`?
- Why should an unknown exception be re-raised instead of mapped to a generic
  expected error?

## Related chapters

- [Continuations, CPS, and combinators](continuations-cps-and-combinators.md)
- [Lwt](lwt.md)
- [Exceptions, cancellation, and resource safety](exceptions-cancellation-and-resource-safety.md)
- [Polymorphic variants and row types](polymorphic-variants-and-row-types.md)
- [Advanced pattern matching](advanced-pattern-matching.md)

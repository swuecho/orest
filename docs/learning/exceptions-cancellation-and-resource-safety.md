# Exceptions, cancellation, and resource safety

OCaml exceptions represent non-local control flow. `result` represents an
expected outcome in a function's visible type. Robust applications use both,
but assign them different jobs.

## Exceptions and typed errors

```ocaml
exception Invalid_configuration of string

let require value =
  match value with
  | Some value -> value
  | None -> raise (Invalid_configuration "missing value")
```

Exceptions are extensible values and are not listed in the function type.
Use `result` for failures callers are expected to inspect, such as
`App_error.t`. Preserve exceptions for defects, cancellation, and failures
that cannot be handled meaningfully at the current boundary.

## Catch narrowly

```ocaml
try parse text with
| Failure message -> Error message
```

Catch only exceptions whose meaning is understood. A broad `with _` can
silently convert cancellation, out-of-memory conditions, or programmer defects
into misleading business errors.

## Cleanup must run on every exit

Synchronous code can use `Fun.protect`:

```ocaml
Fun.protect
  ~finally:(fun () -> close_in_noerr channel)
  (fun () -> read_all channel)
```

Asynchronous Lwt code needs asynchronous finalization:

```ocaml
Lwt.finalize
  (fun () -> use resource)
  (fun () -> release resource)
```

`support/lifecycle/scoped_resource.ml` implements precisely this bracket
pattern after successful acquisition. `bin/main.ml` uses `Lwt.finalize` around
process resources, and `lib/web/framework/server_shutdown.ml` uses it to decrement the
active-request count even when a request fails.

## Cancellation is not an application error

Lwt cancellation travels as an exception through a promise. Code that catches
all exceptions and maps them to `App_error.t` can accidentally prevent prompt
shutdown. Finalizers should release resources and then allow cancellation to
continue unless the API explicitly owns cancellation policy.

## Cleanup failure policy

If both the operation and cleanup fail, decide which failure wins and how the
other is logged. The choice is domain-specific; silently dropping either one
makes diagnosis difficult. Cleanup should also be idempotent where repeated
shutdown signals are possible.

## Safety checklist

1. Acquire before entering the protected operation.
2. Install cleanup immediately after successful acquisition.
3. Release on success, typed error, exception, and cancellation.
4. Avoid blocking cleanup on the cooperative scheduler.
5. Translate exceptions only at an intentional architectural boundary.
6. Preserve backtraces when re-raising with `raise`/`Printexc.raise_with_backtrace`.

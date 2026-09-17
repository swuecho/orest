# Continuations, CPS, and combinators

A continuation represents “what happens next.” Continuation-passing style
(CPS) makes that next step an explicit function argument.

## Direct style and CPS

Direct style:

```ocaml
let parse_and_double text =
  let number = int_of_string text in
  number * 2
```

CPS:

```ocaml
let parse text next = next (int_of_string text)

let parse_and_double text =
  parse text (fun number -> number * 2)
```

`next` is the continuation.

## Two continuations for outcomes

```ocaml
let parse text ~success ~failure =
  match int_of_string_opt text with
  | Some number -> success number
  | None -> failure "invalid integer"
```

This makes control flow composable, though `result` is often clearer when
control does not need to be captured explicitly.

## Repository endpoint pipeline

The endpoint compiler uses currying rather than continuations: a route applies
its path parameters to a handler and returns the function that is left, which the
compiler then applies to the authentication context, the body, and the decoded
parameters. Partial application, not a callback protocol, is what threads the
stages together. See `../product/curried-handler-arguments.md` for the full
expansion.

## Lwt composition

`Lwt.bind promise next` invokes `next` after the promise resolves successfully.
This resembles CPS, but an `'a Lwt.t` is a concrete promise value managed by a
scheduler. CPS is a broader program transformation and does not itself provide
I/O readiness, cancellation, or promises.

## Tail calls

A call in tail position returns its result directly. CPS can turn some pending
work into tail calls, but it also creates closures and makes control flow less
local. OCaml does not promise optimization for arbitrary non-tail recursion.

## When to use CPS

Use explicit continuations when callers genuinely control the next step,
multiple outcomes need separate handlers, or a library protocol is naturally
callback-based. Prefer direct style, `result`, and `let*` when they express the
same behavior more clearly.

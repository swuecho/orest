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

The endpoint helpers pass continuations such as:

```ocaml
fun credentials request ->
  Endpoint.respond request encode (service.login credentials)
```

The decoder supplies decoded data to the continuation; validation supplies a
validated command; each stage continues to carry `Dream.request`. Currying and
partial application make the pipeline concise. See
`ocaml-hidden-request-parameter.md` for its full expansion.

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


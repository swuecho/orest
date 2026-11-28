# Type-safe state machines with phantom types and GADTs

Type-state APIs make invalid transitions unrepresentable by indexing a value
with its compile-time state.

## Phantom-state handles

```ocaml
type closed
type open_

type 'state connection = {
  descriptor : int;
}

val connect : closed connection -> open_ connection
val query : open_ connection -> string -> row list
val close : open_ connection -> closed connection
```

The state parameter need not appear in stored data. It prevents `query` from
accepting a statically closed connection.

## GADT construction evidence

```ocaml
type _ connection =
  | Closed : closed connection
  | Open : handle -> open_ connection
```

Now pattern matching can reveal which state is present. Use a GADT when runtime
constructors and state indices must correspond; use a phantom parameter when
only API signatures need the distinction.

## Repository examples

The endpoint operation is a multi-dimensional type-state machine:

- body state: `has_body` or `no_body`;
- authentication context;
- output type;
- success value: `Json` or `No_content`, a private variant that fixes the output type.

Builder functions perform legal transitions, and `to_handler` consumes the
completed specification. Query cardinality similarly indexes descriptors with
`one`, `many`, `exec`, or `exec_rows`.

## Linear ownership limitation

OCaml values may be aliased. A type-state transition that returns a new state
does not invalidate every old alias:

```ocaml
let old = connection in
let opened = connect connection in
(* old may still exist *)
```

Type-state proves that functions receive correctly indexed values; it does not
provide linear or affine ownership. Runtime checks may still be needed for
external resources.

## Design guidance

Encode a state when it changes which operations are legal and callers can
reasonably follow the transitions. Avoid encoding incidental runtime details
that cause large signatures without preventing meaningful mistakes.

# Mutable state and the OCaml runtime

OCaml is functional-first, not mutation-free. References, arrays, bytes, and
mutable record fields are useful when ownership and invariants are explicit.

## References and mutable fields

```ocaml
let count = ref 0
incr count
```

A reference is a one-field mutable cell. Records can expose mutation more
directly:

```ocaml
type state = {
  mutable active_requests : int;
  mutable shutting_down : bool;
}
```

`lib/web/framework/server_shutdown.ml` uses this shape because the state belongs to one
Lwt scheduler domain and is updated synchronously between yields. If accessed
from multiple Domains, it would need synchronization.

## Aliasing

```ocaml
let first = ref 0
let second = first
second := 1
```

Both names point to the same cell. Many mutation bugs are ownership bugs: code
forgets that another alias can observe or modify the value.

## Structural and physical equality

- `=` compares values structurally.
- `==` asks whether values are physically the same immediate value or heap block.

Physical equality is rarely the right domain operation. It is representation-
sensitive and should not replace stable identifiers such as `User_id.t`.

## Arrays, strings, and bytes

Arrays and `bytes` are mutable. Modern OCaml strings are immutable. Convert
explicitly when an API needs a mutable byte buffer, and avoid retaining a large
backing object merely because a small derived value is needed.

## Closures and allocation

A closure contains code plus captured environment. Partial application and
callbacks may allocate closures; this is normally fine. Measure before
rewriting clear combinator code for allocation reduction.

## Garbage collection

The GC reclaims unreachable OCaml heap values. It does not provide timely
release of scarce external resources such as database connections and sockets.
Use explicit scoped cleanup, as in `Scoped_resource.use`, rather than finalizers.

Weak pointers and ephemerons support caches whose entries should not keep keys
alive. They are specialized tools and do not replace ordinary ownership.

## Mutation checklist

1. Who owns the mutable object?
2. Which aliases can reach it?
3. Can an Lwt yield expose a partially updated invariant?
4. Can multiple Domains access it?
5. Would an immutable state transition be clearer?
6. Is explicit cleanup required independently of garbage collection?

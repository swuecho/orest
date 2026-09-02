# OCaml 5 effects and multicore concurrency

OCaml 5 provides Domains for parallel execution and effect handlers for
user-defined control effects. These concepts are separate from Lwt promises,
although libraries can use effects to implement direct-style concurrency.

## Concurrency versus parallelism

- Concurrency means multiple tasks make progress over overlapping time.
- Parallelism means instructions execute simultaneously on multiple cores.

This repository's Lwt server is concurrent but ordinarily runs OCaml callbacks
on one domain. Waiting for PostgreSQL yields to other promises; CPU-heavy work
does not automatically move to another core.

## Domains

```ocaml
let worker = Domain.spawn (fun () -> expensive_computation ())
let result = Domain.join worker
```

Domains share the OCaml heap. Shared mutable state requires synchronization
with `Atomic`, mutexes, or a higher-level concurrency structure. Avoid spawning
one domain per HTTP request; use a bounded pool for CPU work.

## Effects

A simplified effect declaration and handler looks like:

```ocaml
type _ Effect.t += Read_config : string Effect.t

let program () =
  let value = Effect.perform Read_config in
  String.length value
```

A deep handler can interpret `Read_config`, receiving a continuation that
represents the rest of the computation. Continuations are one-shot: resume or
discontinue them at most once.

Effect-handler APIs are evolving and depend on the chosen OCaml version and
library. Treat the example as a conceptual introduction and check the compiler
version before adopting a concrete handler API.

## Effects versus the application effect plan

[`docs/product/application-effect-plan.md`](../product/application-effect-plan.md)
describes a Reader + Result + Lwt value built
from ordinary functions and promises. It does not use OCaml 5 algebraic
effects. The shared word “effect” means “described computation” in the plan,
not `Effect.perform`.

## Effects versus Lwt

| Lwt | Algebraic effects |
| --- | --- |
| Explicit `'a Lwt.t` values | Direct-style operations may perform effects |
| Composition with `bind`/`let*` | Composition captured by handlers |
| Mature ecosystem used by Dream/Caqti | Foundation for newer fiber runtimes |
| Cancellation defined by Lwt | Cancellation policy defined by the runtime/handler |

Do not mix runtimes casually. Database drivers, HTTP servers, cancellation,
and resource scopes must agree on one scheduling model or have a carefully
designed bridge.

## Memory-model rule

Within one domain, ordinary sequential reasoning still applies. Across
domains, unsynchronized reads and writes are data races. `Atomic` establishes
the required synchronization for simple shared values; larger invariants often
need a mutex or ownership transfer.

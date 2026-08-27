# Advanced OCaml engineering toolbox

Advanced language knowledge must be paired with tools for verification,
performance diagnosis, representation awareness, and foreign interfaces.

## Compile-time tests

This repository's `test/endpoint_type_safety_test.ml` demonstrates that
important invariants deserve compilation-oriented tests as well as runtime
tests. For rejected examples, small fixtures can be compiled expecting failure
and checked for a stable diagnostic category rather than an entire fragile
error message.

## Property and fuzz testing

Property-based tests are useful for opaque value constructors, serializers,
slug normalization, and round trips:

```text
decode (encode value) = Ok value
normalise (normalise text) = normalise text
```

Fuzz parsers and PPX inputs because malformed boundary data and unusual AST
shapes are difficult to enumerate manually.

## Inspect inferred and generated code

Useful compiler workflows include:

- `ocamlc -i` for inferred interfaces;
- Dune's preprocessed-source output for PPX expansion;
- `-dparsetree` for parsed ASTs;
- warning-as-error policies for exhaustiveness and unused declarations.

The PPX tutorials in this repository show a complete inspect–rewrite–verify
loop.

## Profiling and allocation

Measure wall time, CPU time, allocation, and GC behavior separately. An Lwt
request may be slow because it waits for I/O while consuming little CPU.
Conversely, a synchronous password hash can occupy the scheduler even if it
allocates little.

Benchmark realistic workloads, keep optimized and instrumented builds
distinct, and optimize only after locating a dominant cost.

## Runtime representation

OCaml values may be immediate integers or pointers to heap blocks. Compiler
optimizations and unboxed representations can change allocation behavior, but
application code should not depend on undocumented layouts. Structural equality
and polymorphic comparison may recursively inspect values and may be unsuitable
for functions, cyclic structures, or domain-specific ordering.

Prefer explicit equality and comparison functions for domain types.

## Serialization and marshalling

`Marshal` is OCaml-specific and unsafe for untrusted input. It is not a stable
cross-version application protocol. This repository correctly uses explicit
JSON DTOs and generated PostgreSQL codecs at boundaries.

## C FFI

Foreign stubs must respect GC movement, rooting rules, runtime-lock rules, and
exception boundaries. Blocking C calls should release the runtime appropriately;
callbacks into OCaml must reacquire it. Prefer maintained bindings or a binding
generator unless the integration requires custom stubs.

FFI mistakes can violate memory safety despite OCaml's type system, so they
need platform tests, sanitizers where applicable, and narrowly reviewed unsafe
code.

## Dune library boundaries

Wrapped libraries, explicit dependencies, `.mli` files, and separate test
executables are part of advanced type-driven design: they decide which names
and representations clients can observe. The repository's layered Dune files
enforce architecture at build time instead of relying only on conventions.


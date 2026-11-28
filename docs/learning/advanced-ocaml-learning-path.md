# Advanced OCaml learning path

This index turns the repository documentation into a progressive advanced
OCaml curriculum. Read the linked source files while working through each
guide: advanced type-system features become much clearer when attached to real
programs rather than isolated syntax.

## Prerequisites

Be comfortable with ordinary variants and records, pattern matching, modules,
curried functions, labeled arguments, and `result`/`option` before beginning.
Two short chapters cover the parts of that ground this repository leans on most:

- [Labeled and optional arguments](labeled-and-optional-arguments.md)
- [Operators and local open](operators-and-local-open.md)

To read the repository's code before working through the stages, start with
[hard OCaml features in orest](hard-features-in-orest.md).

## Stage 1: inference and abstraction

1. [Type inference, generalization, variance, and the value restriction](ocaml-type-system-deep-dive.md)
2. [Abstract, private, generative, and extensible types](abstract-private-and-generative-types.md)
3. [Advanced pattern matching](advanced-pattern-matching.md)

The repository's domain `.mli` files and private service records provide the
main examples for this stage.

## Stage 2: modules and open composition

1. [First-class modules](first-class-modules.md)
2. [Functors and module-type constraints](functors-and-module-types.md)
3. [Recursive, included, and extensible modules](recursive-and-extensible-modules.md)
4. [`include`, `type nonrec`, and signature re-exports](include-nonrec-and-signature-reexports.md)
5. [Polymorphic variants and row types](polymorphic-variants-and-row-types.md)

These guides distinguish three common ways to package behavior: records,
modules, and first-class modules.

## Stage 3: indexed and hidden types

1. [GADT syntax](gadt-syntax-guide.md)
2. [Existential types](ocaml-existential-types.md)
3. [Advanced GADT programming](advanced-gadt-programming.md)
4. [Higher-rank polymorphism](higher-rank-polymorphism.md)
5. [Type-safe state machines](type-safe-state-machines.md)
6. [Patterns behind `forall` and `exists`](patterns-behind-forall-and-exists.md)

The endpoint operation and typed query cardinality descriptors are the central
repository examples.

## Stage 4: control flow and effects

1. [Continuation-passing style and combinators](continuations-cps-and-combinators.md)
2. [Lwt](lwt.md)
3. [Lwt scheduler behavior](lwt-scheduler.md)
4. [Exceptions, cancellation, and resource safety](exceptions-cancellation-and-resource-safety.md)
5. [OCaml 5 effects and multicore concurrency](ocaml-5-effects-and-concurrency.md)

## Stage 5: runtime and engineering

1. [Mutable state and the OCaml runtime](mutable-state-and-runtime.md)
2. [Laziness, sequences, and streaming](lazy-sequences-and-streaming.md)
3. [Objects and polymorphic methods](objects-and-polymorphic-methods.md)
4. [Testing, profiling, representation, and FFI](advanced-ocaml-toolbox.md)
5. [PPX rewriting](ppx-guide.md) and [the PPX tutorial](ppx-rewriting-tutorial.md)

## How to study each chapter

For each feature:

1. Predict the type of every example before checking it in `utop`.
2. Make one intentional type error and read the complete compiler message.
3. Reduce the example to its smallest compiling form.
4. Locate the corresponding repository example when one is linked.
5. Write a small test proving both an accepted and rejected use.

Documentation teaches the model; compiler-guided exercises make it durable.

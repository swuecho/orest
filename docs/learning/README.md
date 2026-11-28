# OCaml curriculum

This curriculum teaches reusable OCaml concepts through examples drawn from
the application. For project setup, architecture, APIs, and operations, use the
[product documentation](../product/README.md).

The recommended sequence is the [advanced OCaml learning
path](advanced-ocaml-learning-path.md), which organizes the chapters into:

1. Type inference and data modeling
2. Modules and abstraction
3. GADTs and advanced typing
4. Control flow, concurrency, and effects
5. Runtime and engineering tools

Readers who already know OCaml and want to read this repository's code can
start at [hard OCaml features in orest](hard-features-in-orest.md), which maps
each hard feature to where it is used and the chapter that teaches it.

Readers working on a specific feature can enter directly through chapters such
as [Lwt](lwt.md), [first-class modules](first-class-modules.md), [GADT
syntax](gadt-syntax-guide.md), or [PPX rewriting](ppx-guide.md). The build and
error-composition chapters, [Dune, opam, and the build
model](dune-opam-and-build-model.md) and [Result, option, and error
composition](result-option-and-error-composition.md), are references on their
own.

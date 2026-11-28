# Recursive, included, and extensible modules

Most OCaml modules form an acyclic dependency graph. This guide covers tools
for composing signatures and the rarer cases where module recursion or open
extension is justified.

## `open` versus `include`

```ocaml
open Validation
```

makes names available for lookup inside the current scope. It does not
re-export them as newly defined components.

```ocaml
include Validation
```

copies the included module's components into the enclosing structure or
signature and normally re-exports them.

Use qualified names by default, local `open` for readability, and `include`
when intentionally building a larger API from another one.

The repository's `include` idioms, such as including a functor application,
`type nonrec`, and re-exporting a signature with
`module type of struct include M end`, have their own chapter:
[`include`, `type nonrec`, and signature re-exports](include-nonrec-and-signature-reexports.md).

## Signature inclusion

```ocaml
module type Identifiable = sig
  type t
  val id : t -> int
end

module type Named = sig
  include Identifiable
  val name : t -> string
end
```

The included `t` is the same component used by `name`. Constraints can refine
it with `with type` when composing signatures.

## Recursive modules

```ocaml
module rec Tree : sig
  type t = Leaf | Node of Forest.t
end = struct
  type t = Leaf | Node of Forest.t
end
and Forest : sig
  type t = Tree.t list
end = struct
  type t = Tree.t list
end
```

Recursive modules require explicit signatures and obey initialization-safety
restrictions. Prefer moving shared types into a third non-recursive module
when that gives a clearer dependency graph.

## Module aliases

```ocaml
module Errors = App_error
```

An alias preserves type identity rather than copying a module implementation.
Aliases are useful for stable public paths and library reorganization.

## Open extension points

Extensible variants and extension constructors allow independent modules to
add cases:

```ocaml
type command = ..
type command += Create_user of string
```

This openness trades away ordinary exhaustive matching. The same tradeoff
appears in exceptions, whose constructor set is extensible.

## Repository guidance

The project's Dune libraries deliberately enforce acyclic architectural
boundaries. Recursive modules would usually indicate that a shared domain type
or port needs extraction. `include` should not be used merely to shorten names
because it can obscure which layer owns an API.

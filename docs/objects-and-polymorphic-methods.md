# Objects, classes, and polymorphic methods

OCaml objects are structurally typed: compatibility depends on available
methods rather than a shared nominal class declaration.

## Basic objects

```ocaml
let user = object
  method id = 1
  method name = "Ada"
end

let display value = value#name
```

`display` accepts any object with at least a compatible `name` method. This is
open structural subtyping.

## Classes construct objects

```ocaml
class counter initial = object
  val mutable value = initial
  method current = value
  method increment = value <- value + 1
end
```

Classes support inheritance and self types, but many application designs need
only records of functions or modules.

## Polymorphic methods

```ocaml
class identity = object
  method apply : 'a. 'a -> 'a = fun value -> value
end
```

The explicit quantifier makes each method call choose a fresh type. Without
it, earlier use can specialize the method.

## Why this repository uses records

Ports and services here have known, closed sets of operations. Records provide
direct construction, projection, and simple test doubles without inheritance
or structural-subtyping complexity. Objects are preferable when open method
sets, self types, or inheritance are genuinely part of the problem.

Do not introduce objects merely to imitate class-oriented dependency injection;
private records and module signatures already enforce the required boundaries.


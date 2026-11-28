# Higher-rank polymorphism in OCaml

Ordinary OCaml functions are usually rank-1 polymorphic: type variables are
quantified at the outside of a `let`-bound value. Higher-rank APIs place a
polymorphic value inside another function or data structure.

## What rank means

A type's rank counts how deeply a quantifier `forall` sits on the **left** of
function arrows:

| Rank | Example | Where the `forall` is |
| --- | --- | --- |
| 0 | `int -> int` | nowhere |
| 1 | `forall a. a -> a` | outside the whole type |
| 2 | `(forall a. a -> a) -> int * bool` | inside a parameter |
| 3 | `((forall a. a -> a) -> int) -> bool` | inside a parameter's parameter |

Each step further into the left side of an arrow adds one rank. A quantifier on
the right of an arrow does not, because `int -> forall a. a -> a` means the same
as `forall a. int -> a -> a`.

The rank decides who chooses the type:

- **Rank 1:** the caller chooses. `identity 0` picks `a = int`, and
  `identity true` picks `a = bool`. The function only has to work for the type
  each caller brings.
- **Rank 2:** the function chooses, so the caller must pass something valid for
  every type. A function of type `(forall a. a -> a) -> int * bool` uses its
  argument at `int` and at `bool` itself, so `fun x -> x + 1` is not an
  acceptable argument.

OCaml has no syntax for a `forall` inside an arrow. A polymorphic record field
or object method holds one instead, as the next sections show.

## Who chooses the type?

```ocaml
let identity value = value
```

has conceptual type `forall a. a -> a`. Each caller chooses `a`.

But a function argument is normally monomorphic within one call:

```ocaml
let use f = (f 0, f true)
(* Error: The constructor true has type bool
          but an expression was expected of type int *)
```

A function parameter has one type for the whole body. The first call fixes `f`
to `int -> 'b`, and the second asks it to accept `bool`. OCaml never infers that
a parameter should itself be polymorphic. Even for this small function the
answer would not be unique: `(forall a. a -> a) -> int * bool` and
`(forall a. a -> int) -> int * int` both fit, and neither is more general than
the other. Inference with quantifiers in arbitrary positions is undecidable, so
OCaml infers quantifiers only at the outside of a type and asks the programmer
to write any other one down.

## Polymorphic record fields

The API can explicitly require a function that works for every type:

```ocaml
type identity_function = {
  apply : 'a. 'a -> 'a;
}

let use identity =
  (identity.apply 0, identity.apply true)

let identity = { apply = fun value -> value }
```

The field annotation `'a.` places `forall a` inside the record type. It is part
of the type definition, so every use of the field can see it.

### Why `use` type-checks

The compiler infers `val use : identity_function -> int * bool` in three steps:

1. `identity.apply` uses the label `apply`, which belongs to
   `identity_function`. That gives `identity : identity_function` without an
   annotation.
2. Each read of `identity.apply` takes a **fresh copy** of the field's type
   `'a. 'a -> 'a`, the same way each use of a `let`-bound polymorphic function
   does. The first read sets `'a := int`, so `identity.apply 0 : int`. The
   second sets `'a := bool`, so `identity.apply true : bool`.
3. The two copies are independent, so they do not conflict.

The record does not make inference smarter. It carries the rank-2 information
that the plain `let use f = ...` version could not infer.

### The producer pays for it

Because every consumer may use `apply` at any type, building the record checks
that the stored function really works for every `a`:

```ocaml
let identity = { apply = fun value -> value }  (* accepted *)

let bad = { apply = fun x -> x + 1 }
(* Error: This field value has type int -> int which is less general than
          'a. 'a -> 'a *)
```

The guarantee is split between the two sides. The producer must supply a
function valid for every type, and in exchange the consumer may choose a
different type at each use.

## Polymorphic methods

Objects can also contain explicitly polymorphic methods:

```ocaml
class identity = object
  method apply : 'a. 'a -> 'a = fun value -> value
end
```

Records are usually simpler unless object subtyping or inheritance is needed.

## Contrast with existentials

- Universal/higher-rank: the consumer chooses the type; the implementation
  must work for every choice.
- Existential: the producer chooses one type and hides it from the consumer.

The endpoint operation's hidden `'request` is existential. A field such as
`map : 'a. ('a -> 'a) -> 'a list -> 'a list` is universal.

## Practical uses

Higher-rank fields are useful for visitors, resource scopes, and callbacks
that must not retain a type-indexed value. They can encode “this callback works
for any resource identity,” preventing that resource from escaping its scope.

Use them sparingly: annotations are explicit, inference is less automatic,
and a first-class module may communicate a complex quantified interface more
clearly.

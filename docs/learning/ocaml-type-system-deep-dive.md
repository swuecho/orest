# OCaml type inference, generalization, and variance

OCaml infers types locally, generalizes eligible variables at `let` bindings,
and restricts generalization when mutation could make polymorphism unsafe.

## Generalization and instantiation

```ocaml
let identity value = value
```

The inferred type is:

```ocaml
val identity : 'a -> 'a
```

The definition is generalized: every use may instantiate `'a` differently.

```ocaml
let number = identity 42
let text = identity "hello"
```

Function parameters are different. Within one invocation they have one fixed
type:

```ocaml
let use_twice f = (f 1, f 2)
```

Here `f` is specialized to `int -> 'a`; it is not independently polymorphic at
each call.

## The value restriction

Unsound polymorphic mutable storage must be rejected:

```ocaml
let cell = ref None
```

OCaml gives the contained type a weak variable such as `'_weak1`. The first
constraining use fixes it:

```ocaml
cell := Some 42
(* cell can no longer store a string option *)
```

If `cell` were fully polymorphic, one use could store an `int` and another read
it as a `string`. The value restriction prevents this.

Syntactic values such as functions are normally generalized:

```ocaml
let empty () = ref None
```

Each call creates a new cell, so `empty : unit -> 'a option ref` is safe.

## The relaxed value restriction

OCaml may generalize variables that occur only covariantly even when an
expression is not a syntactic value. Immutable containers often benefit from
this rule; mutable containers generally cannot.

When inference produces a weak variable, reliable remedies are:

- turn the expression into a function if a fresh value is intended;
- add a concrete type annotation if one type is intended;
- avoid mutation if the value should be reusable polymorphically.

Do not add arbitrary annotations merely to silence the symptom.

## Variance

A type parameter may be covariant, contravariant, or invariant:

```ocaml
type +'a producer = unit -> 'a
type -'a consumer = 'a -> unit
type 'a cell = 'a ref
```

- A producer only returns `'a`, so it is covariant.
- A consumer only accepts `'a`, so it is contravariant.
- A reference both accepts and returns `'a`, so it is invariant.

Variance matters with private types, objects, and polymorphic variants. OCaml
checks declared `+` and `-` annotations rather than trusting them.

## Explicitly polymorphic fields

Ordinary record fields share the record's parameters. A field can instead be
universally quantified itself:

```ocaml
type mapper = {
  map : 'a. ('a -> 'a) -> 'a list -> 'a list;
}

let mapper = { map = List.map }
```

The dot means that every call to `map` may choose a fresh `'a`. This is a
higher-rank feature covered further in
[higher-rank-polymorphism.md](higher-rank-polymorphism.md).

## Polymorphic recursion

A recursively called function is normally monomorphic inside its own body.
Recursive GADT consumers sometimes need an explicit locally abstract type:

```ocaml
let rec evaluate : type a. a expression -> a = function
  | Int value -> value
  | Pair (left, right) -> (evaluate left, evaluate right)
```

The recursive calls may instantiate `evaluate` at different result types.

## Repository connections

The endpoint implementation uses locally abstract variables when matching its
GADTs. The generated query executor similarly preserves the relationship among
parameters, output, and cardinality. Mutable state appears intentionally in
`lib/web/framework/server_shutdown.ml`, where the fields have concrete types and require
no polymorphic generalization.

## Diagnostic checklist

When a type unexpectedly becomes fixed, ask:

1. Is this variable generalized by a `let` binding?
2. Is the right-hand side expansive or mutable?
3. Did an earlier use fix a weak variable?
4. Does the parameter occur positively, negatively, or both?
5. Does recursion require an explicit `type a.` annotation?

# Higher-rank polymorphism in OCaml

Ordinary OCaml functions are usually rank-1 polymorphic: type variables are
quantified at the outside of a `let`-bound value. Higher-rank APIs place a
polymorphic value inside another function or data structure.

## Who chooses the type?

```ocaml
let identity value = value
```

has conceptual type `forall a. a -> a`. Each caller chooses `a`.

But a function argument is normally monomorphic within one call:

```ocaml
let use f = (f 0, f true)  (* rejected *)
```

The first call fixes `f` to accept `int`; the second asks it to accept `bool`.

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

The field annotation places `forall a` inside the record type. The producer of
the record must supply an implementation valid for every `a`.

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


# Patterns behind `forall` and `exists`

[Higher-rank polymorphism](higher-rank-polymorphism.md) and
[existential types](ocaml-existential-types.md#how-exists-and-forall-are-related)
showed that `forall` and `exists` are two sides of one rule, connected by a swap
law and an encoding. The same few ideas recur throughout OCaml. This chapter
groups them into six families, each with a small example and the chapter that
covers it in depth.

Every example compiles with OCaml 5.4.

## 1. Sums and products: the swap law is pattern matching

A function *from* a variant is equivalent to a record of one handler per
constructor:

```ocaml
type shape = Circle of float | Square of float
type 'r handlers = { circle : float -> 'r; square : float -> 'r }

(* shape -> 'r   is equivalent to   'r handlers *)
let to_handlers (f : shape -> 'r) =
  { circle = (fun r -> f (Circle r)); square = (fun s -> f (Square s)) }

let of_handlers h = function Circle r -> h.circle r | Square s -> h.square s
```

A variant is an "or" of its cases, called a sum. A record or tuple is an "and"
of its fields, called a product. Currying is the same law for a tuple:

```ocaml
let curry f a b = f (a, b)      (* ('a * 'b -> 'c) -> 'a -> 'b -> 'c *)
let uncurry f (a, b) = f a b    (* ('a -> 'b -> 'c) -> 'a * 'b -> 'c *)
```

The quantifiers fit the same picture:

- `exists a. T a` is a sum with one case for every possible type `a`.
- `forall a. T a` is a product with one field for every type `a`.

So the swap law, `(exists a. T a) -> R` equivalent to `forall a. (T a -> R)`, is
"a function from a variant is one handler per case", stretched over every type.
This is the Curry–Howard reading of types: a product is "and", a sum is "or", a
function is "implies", and the swap law is a law of logic.

## 2. A value is equivalent to what you can do with it

The existential chapter's `encode` and `decode` worked because a package carries
the same information as the ability to run any consumer on it. Any data type
can be encoded the same way, as its own `match`:

```ocaml
type 'a church_option = { fold : 'r. 'r -> ('a -> 'r) -> 'r }

let of_option = function
  | None -> { fold = (fun none _ -> none) }
  | Some x -> { fold = (fun _ some -> some x) }

let to_option o = o.fold None (fun x -> Some x)
```

`fold` takes one argument per constructor, which is family 1 again. A list
encodes the same way as its `fold_right`. This is called the Church encoding.

Continuation-passing style applies the idea to control flow: instead of
returning a value, a function passes it to "what happens next". `Lwt.bind` is
continuation-passing, which is why `let*` can read like direct code.

Read more: [continuations, CPS, and
combinators](continuations-cps-and-combinators.md) and [Lwt](lwt.md).

## 3. Not knowing a type gives guarantees

Code that cannot inspect a type can only pass it along. So the type alone limits
what the code can do, a property called parametricity:

- A function of type `'a -> 'a` can only return its argument, raise, or loop.
- A function of type `'a list -> 'a list` can only drop, duplicate, or reorder
  elements. It cannot create one.
- An abstract `Email.t` can only be built by `Email.parse`, so no caller can
  skip validation.

A rank-2 field uses the same blindness to keep a value inside a scope:

```ocaml
type 'region handle = Handle of string
type 'a scoped = { run : 'region. 'region handle -> 'a }

let with_handle name body = body.run (Handle name)

let ok = with_handle "db" { run = (fun (Handle name) -> String.length name) }

let leak = with_handle "db" { run = (fun handle -> handle) }
(* Error: This field value has type 'a handle -> 'a handle
          which is less general than 'region. 'region handle -> 'b *)
```

The callback must work for every `'region`, so its result cannot mention the
handle's region, and the handle cannot leave `with_handle`. Haskell's `ST` monad
is built on this trick.

Read more: [abstract, private, and generative
types](abstract-private-and-generative-types.md),
[opaque domain types](../product/opaque-domain-types.md), and [practical uses
of higher-rank types](higher-rank-polymorphism.md#practical-uses).

## 4. Every arrow flips the side

Counting rank, as in [what rank means](higher-rank-polymorphism.md#what-rank-means),
is one case of a general rule. A type on the left of an arrow is consumed, and
one on the right is produced. Each arrow it sits to the left of flips it.

Variance annotations state which side a parameter is on:

```ocaml
type +'a producer = unit -> 'a   (* 'a only comes out *)
type -'a consumer = 'a -> unit   (* 'a only goes in *)
```

Claiming the wrong side is rejected:

```ocaml
type +'a bad = 'a -> unit
(* Error: In this definition, expected parameter variances are not satisfied.
          The 1st type parameter was expected to be covariant,
          but it is injective contravariant. *)
```

Quantifiers flip the same way. A `forall` on the left of an arrow behaves like
an `exists` from outside, which is the swap law of family 1.

Read more: [variance](ocaml-type-system-deep-dive.md#variance).

## 5. Equality as a value

A GADT constructor can carry a proof that two types are the same:

```ocaml
type (_, _) eq = Refl : ('a, 'a) eq

let cast : type a b. (a, b) eq -> a -> b = fun Refl x -> x
```

Matching on `Refl` tells the compiler that `a` and `b` are equal inside the
branch, so `x : a` can be returned as a `b`. Logic defines the same idea with a
`forall`, called Leibniz equality: two things are equal when every property of
one holds for the other. Equality is then "what you can do with it", which is
family 2.

Read more: [equality witnesses](advanced-gadt-programming.md#equality-witnesses)
and [the GADT syntax guide](gadt-syntax-guide.md).

## 6. Data plus interpreters, or a signature of operations

A small language can be described in two ways that mirror family 2.

As **data**, a GADT describes the program and separate functions interpret it:

```ocaml
type _ expr =
  | Int : int -> int expr
  | Bool : bool -> bool expr
  | Add : int expr * int expr -> int expr
  | If : bool expr * 'a expr * 'a expr -> 'a expr

let rec eval : type a. a expr -> a = function
  | Int n -> n
  | Bool b -> b
  | Add (a, b) -> eval a + eval b
  | If (c, t, e) -> if eval c then eval t else eval e
```

As **operations**, a signature lists what a program may use, and each module
that implements it is one interpreter. This is called the tagless-final style:

```ocaml
module type EXPR = sig
  type 'a repr

  val int : int -> int repr
  val bool : bool -> bool repr
  val add : int repr -> int repr -> int repr
  val if_ : bool repr -> 'a repr -> 'a repr -> 'a repr
end

module Program (E : EXPR) = struct
  let it = E.(if_ (bool true) (add (int 1) (int 2)) (int 0))
end
```

`Program` works for every `EXPR`, which is a `forall` over interpreters.
Applying it to an evaluating module gives `3`, and applying it to a printing
module gives `if true then (1 + 2) else 0`.

The two styles trade off in opposite directions:

| | Data and interpreters | Signature of operations |
| --- | --- | --- |
| Add an interpreter | Write one function | Write one module |
| Add a construct | Every interpreter's `match` must change | Every module must change |
| Inspect or transform a program | Easy: it is a value | Hard: it is a function |

orest takes the data side for its central description. One endpoint `Spec` is
read by the server, the OpenAPI export, the client, and the mock server. The
decision record explains why.

Read more: [ADR 0004: a transport-neutral core and
interpreters](../decisions/0004-transport-neutral-core-and-interpreters.md),
[the type-indexed endpoint tutorial](../product/type-indexed-endpoint-tutorial.md),
and [functors and module types](functors-and-module-types.md).

## The common thread

| Idea | Families |
| --- | --- |
| A function out of an "or" is an "and" of functions | 1 |
| A thing is equivalent to what you can do with it | 2, 5, 6 |
| One side chooses a type, the other side must cope | 3, 4 |

Polymorphic fields, existentials, and their encoding are where all three meet.

## Exercises

1. Write `to_handlers` and `of_handlers` for `'a option`, and confirm that the
   record type you get matches `church_option`'s `fold`.
2. Encode `'a list` as `{ fold : 'r. 'r -> ('a -> 'r -> 'r) -> 'r }` and write
   both conversions.
3. Change `with_handle`'s callback so it returns the handle's name, and confirm
   that it compiles while returning the handle does not.
4. Add a `Mul` construct to both versions of the expression language and count
   the places each one makes you change.

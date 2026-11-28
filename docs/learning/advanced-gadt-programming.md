# Advanced GADT programming

The existing GADT guide explains syntax. This chapter develops common GADT
programming techniques: witnesses, equality proofs, heterogeneous structures,
recursive evaluators, and impossible cases.

## A typed expression language

```ocaml
type _ expression =
  | Int : int -> int expression
  | Bool : bool -> bool expression
  | Add : int expression * int expression -> int expression
  | If : bool expression * 'a expression * 'a expression -> 'a expression
```

The index describes the evaluator's result:

```ocaml
let rec evaluate : type a. a expression -> a = function
  | Int value -> value
  | Bool value -> value
  | Add (left, right) -> evaluate left + evaluate right
  | If (condition, yes, no) ->
      if evaluate condition then evaluate yes else evaluate no
```

`type a.` supplies polymorphic recursion and allows each pattern to refine `a`.

## Equality witnesses

```ocaml
type (_, _) equal = Refl : ('a, 'a) equal
```

Constructing `Refl` proves that its two indices are equal. Pattern matching
turns that proof into a usable type equality:

```ocaml
let cast : type a b. (a, b) equal -> a -> b =
 fun proof value ->
  match proof with
  | Refl -> value
```

There is no unsafe runtime cast here. The only constructor can exist when both
types are the same.

## Singleton witnesses

```ocaml
type _ type_witness =
  | Int_type : int type_witness
  | String_type : string type_witness
```

A witness carries runtime evidence about a compile-time type. It can support
type-safe parsing, comparison, or serialization:

```ocaml
let parse : type a. a type_witness -> string -> a option = function
  | Int_type -> int_of_string_opt
  | String_type -> fun text -> Some text
```

## Existentials and heterogeneous lists

```ocaml
type packed = Pack : 'a type_witness * 'a -> packed

let values = [ Pack (Int_type, 42); Pack (String_type, "hello") ]
```

Each element hides a different `'a`, while its witness remains tied to its
value. This is the same packaging principle used by the endpoint operation's
hidden decoded request type.

## Refutation cases

Some indexed combinations have no constructor. OCaml can record that a branch
is impossible with a refutation case:

```ocaml
type _ only_int = Only_int : int only_int

let impossible : bool only_int -> 'a = function
  | _ -> .
```

The dot asks the exhaustiveness checker to prove that no value can reach the
branch. Prefer it to `assert false` when impossibility follows from types.

## Repository applications

- Endpoint's private `operation` type proves compatible body, context, output, and
  representation choices.
- `Queries.query` fixes the cardinality index to `one`, `many`, `exec`, or
  `exec_rows`.
- Matches in the private endpoint compiler and `Database.execute` open those
  proofs and refine types branch by branch.

## Design test

Before introducing a GADT, ask whether an ordinary variant plus a phantom
parameter already enforces the needed construction rules. Use a GADT when
constructors must produce different indexed results or matching must reveal
type equalities. Avoid indices that never participate in a useful constraint.

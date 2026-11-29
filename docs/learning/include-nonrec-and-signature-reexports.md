# `include`, `type nonrec`, and signature re-exports

The basic difference between `open` and `include` is covered in
[recursive, included, and extensible modules](recursive-and-extensible-modules.md).
This chapter explains three idioms built on `include` that appear in `orest-web/`
and in the domain layers of applications built on it.

## Including a functor application

An application's `email.ml` (an illustration) defines its type and parser, then gains
its JSON codec and OpenAPI schema from a functor:

```ocaml
type t = string

let parse value = ...
let to_string value = value

include Wire.String_value (struct
  type nonrec t = t

  let to_string = to_string
  let parse = parse
end)
```

Read it from the inside out:

1. `struct ... end` is an anonymous module matching `Wire.String_value_spec`:
   a type `t`, `to_string`, and `parse`.
2. `Wire.String_value (...)` applies the functor and returns a module with
   `to_yojson`, `of_yojson`, and `t_openapi_schema`.
3. `include` copies those three values into `Email`, as if they had been
   written there.

Its `email.mli` lists `to_yojson` and `of_yojson`
without mentioning the functor, so the interface does not show where they
came from. Look for `include` in the `.ml` file when a value has no
definition you can find.

## `type nonrec`

In the anonymous module, `type t = t` would be a cycle: type definitions are
recursive by default, so the right-hand `t` would refer to the type being
defined.

```ocaml
type t = t
(* Error: The type abbreviation t is cyclic:
          t = t *)
```

`type nonrec t = t` turns off that recursion for one definition, so the
right-hand `t` means the `t` already in scope, here `Email.t`. Use it whenever
a module needs a type with the same name as an outer one.

## Re-exporting another module's signature

[`orest-web/app_error.mli`](../../orest-web/app_error.mli) re-exports the error
model from the `app_kernel` library so that `open Orest_web` is enough:

```ocaml
(* app_error.mli *)
include module type of struct
  include App_kernel.App_error
end

(* app_error.ml *)
include App_kernel.App_error
```

The obvious form, `include module type of App_kernel.App_error`, is wrong for
this purpose. `module type of M` gives M's signature *without* the equalities
to M's own types. A variant or record type comes back as a new type that only
looks the same:

```ocaml
module Inner = struct
  type t = Foo | Bar
end

module type Plain = module type of Inner
module type Strong = module type of struct include Inner end

module P : Plain = Inner
module Q : Strong = Inner

let ok : Q.t = Inner.Foo
let bad : P.t = Inner.Foo
(* Error: The constructor Inner.Foo belongs to the variant type Inner.t
          but a constructor was expected belonging to the variant type P.t *)
```

Wrapping M in `struct include M end` makes a new structure whose types are
*defined as* M's types (`type t = Inner.t = Foo | Bar`). `module type of` that
structure keeps the equality. `Orest_web.App_error.t` and
`App_kernel.App_error.t` are therefore one type, and an error from either
library matches the other's constructors.

A type abbreviation such as `type t = int` keeps its equation either way. The
difference only shows for abstract, variant, and record types, which is what
error models contain.

## Which idiom to use

| Goal | Idiom |
| --- | --- |
| Add generated or shared values to a module | `include F (struct ... end)` |
| Name a type after an outer type of the same name | `type nonrec t = t` |
| Re-export a module and keep its types equal | `include module type of struct include M end` |
| Use another module's names without re-exporting them | `open M` or `M.( ... )` |

## Exercises

1. Delete `nonrec` in a copy of `email.ml` and read the error.
2. Reproduce the `Plain`/`Strong` example in `utop`, then change `Inner.t` to
   `type t = int` and confirm both forms accept it.
3. Find every `include module type of struct` in `orest-web/` with
   `git grep`, and name the library each one re-exports.

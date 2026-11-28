# Functors and module-type constraints

A functor is a module-level function: it accepts a module and produces a
module. It is useful when a whole implementation should be constructed from a
dependency while preserving abstract types at the module boundary.

## Structures and signatures

```ocaml
module type Repository = sig
  type item
  val find : int -> item option
end
```

The signature exposes operations while keeping `item` abstract.

```ocaml
module Memory_repository = struct
  type item = string
  let find id = if id = 1 then Some "first" else None
end
```

## A basic functor

```ocaml
module Make_service (Repo : Repository) = struct
  let display id =
    match Repo.find id with
    | Some item -> Some item
    | None -> None
end
```

Applying it happens at the module level:

```ocaml
module Service = Make_service (Memory_repository)
```

This differs from this repository's service records, such as the private
records in `lib/application/account_service.mli`. A service record is a
runtime value and can be replaced per request or test. A functor application
usually constructs a module during program assembly.

## Sharing constraints

An abstract type can be revealed or tied to another type:

```ocaml
module type String_repository =
  Repository with type item = string
```

The equality remains visible to users of `String_repository`.

Destructive substitution removes the named type component after replacing it:

```ocaml
module type String_repository =
  Repository with type item := string
```

Use `=` when downstream code should refer to `M.item`; use `:=` when only the
substituted representation matters and the extra type name would be noise.

## Applicative and generative behavior

Ordinary applications of the same path-based functor preserve useful type
equalities in OCaml's applicative module system. A generative functor can create
a fresh abstract identity per application:

```ocaml
module Make_id () : sig
  type t
  val create : int -> t
end = struct
  type t = int
  let create value = value
end

module User_id = Make_id ()
module Article_id = Make_id ()
```

Even though both implementations use `int`, `User_id.t` and `Article_id.t`
cannot be mixed.

The repository achieves similar separation with individual abstract modules
such as `User_id`, `Article_id`, and `Comment_id`, without using functors.

[`String_value.Make`](../../lib/domain/string_value.mli) is an ordinary
applicative functor, and the argument decides whether two results share a
type. Two applications to the same module path share their abstract type:

```ocaml
module R = struct
  let trim = false
  let minimum_length = 1
end

module A = String_value.Make (R)
module B = String_value.Make (R)
(* A.t = B.t *)
```

[`password.ml`](../../lib/domain/password.ml) and
[`new_password.ml`](../../lib/domain/new_password.ml) instead apply it to an
anonymous `struct ... end`. An anonymous structure has no path, so each
application has its own `t`, even when the rules are identical. Both modules
also hide `t` behind their own `.mli`.

## Functors, first-class modules, and records

| Mechanism | Level | Best fit |
| --- | --- | --- |
| Functor | Module | Build an implementation from module dependencies |
| First-class module | Value | Store or pass a module dynamically |
| Record of functions | Value | Lightweight runtime dependency injection |

`lib/infrastructure/database.ml` uses a first-class
`Caqti_lwt.CONNECTION` because a pool returns connections dynamically. The
application services use records because tests can cheaply provide alternate
functions. A functor would be reasonable for a library whose result exposes a
substantial module API or dependent abstract types.

## Practical rule

Choose the least powerful packaging mechanism that preserves the identities
and equalities your API needs. Functors are not inherently more type-safe than
records; their advantage is module-level abstraction and type components.

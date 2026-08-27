# Abstract, private, generative, and extensible types

OCaml signatures control not only which values are visible but also what
clients may know and construct about types.

## Transparent and abstract types

```ocaml
module type Transparent = sig
  type t = string
end

module type Abstract = sig
  type t
  val of_string : string -> t
  val to_string : t -> string
end
```

Clients of `Transparent` know that `t` is `string`. Clients of `Abstract` know
only the operations supplied by the module.

The repository's modules such as `Email`, `Username`, and `Article_id` expose
abstract `t` types in `.mli` files. Their `.ml` representations remain private,
preventing boundary code from bypassing validation or mixing identifiers.

## Private abbreviations

```ocaml
type t = private string
```

Clients know the representation and can explicitly coerce a `t` to `string`,
but they cannot manufacture a `t` directly from any string. Only the defining
module can construct one.

## Private records and variants

This repository uses private service records:

```ocaml
type t = private {
  login : credentials -> (user, App_error.t) result Lwt.t;
}
```

Clients can project `service.login` but cannot create an arbitrary service
record; construction remains controlled by the implementation.

A private variant similarly permits matching but restricts construction:

```ocaml
type state = private Ready | Failed of string
```

Use this asymmetry only deliberately: observing representation is a lasting
API commitment.

## Generative type identity

```ocaml
module Make_id () : sig
  type t
  val of_int : int -> t
end = struct
  type t = int
  let of_int value = value
end
```

Every generative application can produce a fresh abstract identity. This is
stronger than merely hiding that both implementations use `int`.

## Extensible variants

```ocaml
type event = ..
type event += Started
type event += Failed of string
```

Separate modules may add constructors later. Consequently, consumers cannot
assume they know the complete constructor set and generally need a fallback.

Extensible variants suit plugin protocols and exception-like open ecosystems.
They are a poor fit for `App_error.t`, where exhaustive centralized mapping is
valuable.

## Choosing an abstraction

- Use `type t` when clients need no representation knowledge.
- Use `type t = private representation` when clients benefit from reading or
  coercing the representation but construction must remain controlled.
- Use a generative module when separate applications need distinct identities.
- Use an extensible variant only when independent modules must add cases.

# Polymorphic variants and row types

Polymorphic variants use backtick constructors and do not require one named
type declaration before use.

```ocaml
let status_text = function
  | `Ready -> "ready"
  | `Failed message -> message
```

## Closed rows

An exact variant set is written:

```ocaml
type status = [ `Ready | `Failed of string ]
```

The function can be annotated with that closed row:

```ocaml
let status_text : status -> string = function
  | `Ready -> "ready"
  | `Failed message -> message
```

## Lower and upper bounds

```ocaml
[> `Not_found ]
```

means the row contains at least `Not_found` and may contain more constructors.

```ocaml
[< `Not_found | `Unauthorized ]
```

means the row contains no constructors outside that upper bound, though it may
contain fewer.

The inferred row variable tracks which constructors are permitted or required.
Read complete inferred types carefully; `>` and `<` are constraints, not
directional data conversions.

## Composing open error sets

```ocaml
type common_error = [ `Not_found | `Unauthorized ]

let describe_common = function
  | `Not_found -> "not found"
  | `Unauthorized -> "unauthorized"

let describe = function
  | #common_error as error -> describe_common error
  | `Conflict -> "conflict"
```

Named polymorphic-variant abbreviations and `#type_name` patterns can compose
related rows without creating one global variant.

## Comparison with this repository

The project uses the ordinary variant `App_error.t`. That is a good choice for
a closed application boundary: exhaustive matching should reveal whenever a
new error requires HTTP mapping or logging.

Polymorphic variants would be more attractive for small composable libraries
where each function contributes an open subset of errors. Their flexibility
can make inferred signatures and error messages harder to understand, and an
accidentally open row may weaken exhaustiveness guarantees.

## Objects use row-like reasoning too

Object types are structurally typed:

```ocaml
let name object_ = object_#name
```

The inferred argument type requires at least a `name` method. Both object types
and polymorphic variants demonstrate row polymorphism: values can be constrained
by a set of available labels rather than one nominal declaration.

## Selection rule

Use an ordinary variant when constructors belong to one domain concept and the
set should be controlled centrally. Use a polymorphic variant when independent
components genuinely need open structural composition.

# Advanced pattern matching in OCaml

Pattern matching decomposes data, introduces names, and—when used with GADTs—
can refine types.

## Alias and nested patterns

```ocaml
let classify = function
  | ({ status = (`Ready | `Running) } as job) -> `Active job
  | job -> `Inactive job
```

`as` retains the whole matched value while the nested pattern inspects part of
it.

## Or-pattern rules

Both sides of an or-pattern must bind the same names with compatible types:

```ocaml
| Some (`User id | `Admin id) -> id
```

This restriction ensures the branch body has one environment regardless of
which alternative matched. The grouped constructors in `Database.execute`
work because every query constructor exposes an operation name and execution
function with a branch-compatible type.

## Guards and exhaustiveness

```ocaml
match value with
| number when number > 0 -> `Positive
| _ -> `Other
```

A guard is arbitrary code. The compiler generally cannot use it to prove
exhaustiveness, so include a structural fallback.

## GADT refinement

```ocaml
let default : type a. a type_witness -> a = function
  | Int_type -> 0
  | String_type -> ""
```

Each constructor refines `a`. An ordinary type variable may become fixed by
the first branch, which is why locally abstract `type a.` syntax matters.

## Refutation and impossible states

Use `| _ -> .` when the type indices prove that no constructor can inhabit an
input. The compiler checks the claim. `assert false` merely postpones failure
until runtime.

## Warning-driven design

Treat exhaustiveness and redundancy warnings as API feedback:

- a missing case may expose an unhandled domain transition;
- a redundant case may show that earlier patterns are too broad;
- an unexpectedly required wildcard may mean a type is more open than intended;
- a GADT warning may reveal that indices do not encode the expected invariant.

Prefer small helper matches with precise input types over one large wildcard-
heavy match.


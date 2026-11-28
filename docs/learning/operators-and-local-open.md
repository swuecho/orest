# Operators and local open

Routes in this repository are written as small expressions:

```ocaml
Route.(root / "api" / "api-keys" /: key_id)
```

Two features make that line work. A local open brings `Route`'s names into
scope, and `/`, `/:`, and `/?` are ordinary functions with operator names.

## Local open

`M.( expr )` opens `M` for that one expression only. `let open M in body` does
the same for `body`:

```ocaml
Route.(root / "api" / "users")

let open Route in
root / "api" / "users"
```

Prefer the parenthesized form for a single expression, because the reader sees
exactly where the open ends.

## A local open can shadow your names

Inside `Route.( ... )`, **every** name `Route` exports takes priority over the
names around it. [`route.mli`](../../orest-web/route.mli) exports `root`,
`param`, `scope`, `pattern`, `parameters`, `apply`, `format`, `render`, and
`reformat`, besides the operators. A local variable with one of those names
silently refers to `Route`'s value inside the parentheses:

```ocaml
module Route = struct
  let root = "/"
  let name = "route"
  let ( / ) a b = a ^ "/" ^ b
end

let name = "mine"
let r = Route.(root / name)   (* "//route", not "//mine" *)
```

The warnings that report this, 44 and 45 (`open-shadow-identifier`), are off by
default. Keep local opens small, and qualify any name the module also defines.

## Defining an operator

An operator is a function whose name is made of symbol characters. Wrap the
name in parentheses to define it or to use it as a value:

```ocaml
let ( / ) route segment = concat route (static segment)
let ( /: ) route param = concat route (Param (param, End))

List.fold_left ( + ) 0 [ 1; 2; 3 ]
```

Write `( * )` with spaces. `(*)` opens a comment:

```ocaml
List.fold_left (*) 1 [ 2; 3 ]
(* Warning 1 [comment-start]: this (* is the start of a comment.
   Hint: Did you forget spaces when writing the infix operator ( * )? *)
```

## Precedence comes from the first character

An operator's precedence and associativity come from its **first character**,
not from its definition. The rows that matter in this repository, from tightest
binding to loosest:

| First character | Examples | Associativity |
| --- | --- | --- |
| `**` | `**` | right |
| `*` `/` `%` | `*`, `/`, `/:`, `/?` | left |
| `+` `-` | `+`, `+.` | left |
| `@` `^` | `@`, `@@`, `^` | right |
| `=` `<` `>` `\|` `&` `$` | `=`, `<>`, `\|>`, `>>=` | left |

Consequences:

- `/`, `/:`, and `/?` all start with `/`, so they share one level and group left:
  `root / "api" /: id` is `(root / "api") /: id`, which is what `Route` needs.
- `/` binds tighter than `^`, so `root / prefix ^ "s"` parses as
  `(root / prefix) ^ "s"` and is a type error. Write `root / (prefix ^ "s")`.
- `x |> f |> g` groups left, and `f @@ g @@ x` groups right. Both read as
  "apply in this order" for that reason.
- A new operator `|+` is in the `|` row. `1 |+ 2 * 3` is `7`, because `*` binds
  tighter.

The [OCaml manual's expression
table](https://ocaml.org/manual/latest/expr.html#ss:precedence-and-associativity)
has the full list.

## Binding operators

`let*`, `let+`, and `and+` are operators too, defined by a module's `Syntax`
submodule. The open at the top of a file decides which ones are in scope. See
[binding operators in the result chapter](result-option-and-error-composition.md#binding-operators-are-ordinary-functions).

## Exercises

1. In `utop`, define `( /: )` and `( ^^ )`, and predict how
   `"a" /: "b" ^^ "c"` groups before evaluating it.
2. Add a local variable named `pattern` next to a `Route.( ... )` expression,
   use it inside the parentheses, and read the type error.
3. Rewrite `Route.(root / "api" / "users")` without the local open, using only
   qualified names.

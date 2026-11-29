# Hard OCaml features in orest

This page is for a reader with about a year of OCaml who wants to read this
repository's code fluently. Each row names a feature that is harder than it
looks, where orest uses it, the chapter that teaches it, and the trap to watch
for. The rows are ordered from the features met earliest in everyday code to the
hardest ones.

## Everyday code

| Feature | Where in orest | Chapter | Trap |
| --- | --- | --- | --- |
| Binding operators `let*` / `let+` | [`notes.ml`](../../starter/src/notes.ml) opens `App_effect.Syntax` | [Binding operators](result-option-and-error-composition.md#binding-operators-are-ordinary-functions) | The `Syntax` module opened at the top decides what `let*` means. [`form_data.ml`](../../orest-web/form_data.ml) uses `Result.bind` under the same spelling. |
| Labeled and optional arguments | [`response.mli`](../../orest-web/response.mli), `Spec.post` in [`starter/src/notes.ml`](../../starter/src/notes.ml) | [Labeled and optional arguments](labeled-and-optional-arguments.md) | A builder ends in `unit ->` so its optional arguments can be left out. |
| Polymorphic variants | Yojson values (`` `Assoc ``, `` `String ``) and `Http` statuses (`` `Created ``) | [Polymorphic variants](polymorphic-variants-and-row-types.md#yojson-and-http-values-are-polymorphic-variants) | A misspelled tag is a new tag, and the error appears where the value is used. |
| Local open and custom operators | `Route.(root / "notes" /: note_id)` in [`notes.ml`](../../starter/src/notes.ml) | [Operators and local open](operators-and-local-open.md) | Precedence comes from the operator's first character, and a local open shadows your own names. |

## The module system

| Feature | Where in orest | Chapter | Trap |
| --- | --- | --- | --- |
| `type nonrec` | [`json_field.mli`](../../support/dto_support/json_field.mli) | [`include` and `type nonrec`](include-nonrec-and-signature-reexports.md) | Values in the `.mli` with no definition in the `.ml` come from an `include`. |
| `include module type of struct include M end` | [`app_error.mli`](../../orest-web/app_error.mli) | [Signature re-exports](include-nonrec-and-signature-reexports.md#re-exporting-another-modules-signature) | Plain `module type of M` makes M's variant and record types new, unequal types. |
| Functors | [`Spec.Scope`](../../orest-web/spec.mli), applied in [`http_core_test.ml`](../../orest-web/test/core/http_core_test.ml) | [Functors](functors-and-module-types.md#applicative-and-generative-behavior) | Applications to the same module path share a type, but applications to anonymous structures do not. |
| Abstract and `private` types | `infrastructure_failure` in [`app_error.mli`](../../support/app_kernel/app_error.mli) | [Abstract and private types](abstract-private-and-generative-types.md) | A `private` record can be read and matched outside its module but not constructed. |

## Types doing real work

| Feature | Where in orest | Chapter | Trap |
| --- | --- | --- | --- |
| First-class modules | `(module Caqti_lwt.CONNECTION)` in [`database.ml`](../../support/orest_qb/database.ml) | [First-class modules](first-class-modules.md) | A module packed as a value must be unpacked with `(val ...)` before its contents can be used. |
| Phantom types | `filtered` and `plain` in qb's `('r, 'a, 'w) query`, which keep an `update` without a `where` from compiling | [state machines](type-safe-state-machines.md), and the history of [typed query cardinality](../history/typed-query-cardinality.md) | The types have no values. They exist only as labels in a type parameter. |
| GADTs | [`route.ml`](../../orest-web/route.ml), `Spec.Any` in [`spec.mli`](../../orest-web/spec.mli) | [GADT syntax](gadt-syntax-guide.md), [existentials](ocaml-existential-types.md), [handler arguments](../product/curried-handler-arguments.md), [the GADT comparison](../product/endpoint-gadt-comparison.md) | Recursion over a GADT needs a locally abstract annotation such as `type h m r.`, and an existential's type cannot escape its match. |
| PPX derivers | `[@@deriving ...]` on the wire types in `starter/src/notes.ml` | [PPX guide](ppx-guide.md#inspecting-generated-output) | The generated functions appear in no source file. Inspect them with `dune describe pp`. |

## Also worth knowing

| Feature | Chapter | Trap |
| --- | --- | --- |
| Weak type variables (`'_weak1`) | [The value restriction](ocaml-type-system-deep-dive.md#the-value-restriction) | A partial application is not generalized. Add the argument back: `let f x = g x`. |
| Lwt and `result` together | [Lwt and result are different layers](lwt.md#lwtt-and-result-are-different-layers) | `Lwt.return (Error e)` and `App_effect.return x` both appear. Know which layer a function returns. |

## Suggested order

1. The everyday-code rows, in order.
2. The module-system rows.
3. First-class modules and phantom types.
4. GADTs last. Read [the pre-GADT endpoint](../product/reference/endpoint_without_gadt.ml)
   beside [`spec.mli`](../../orest-web/spec.mli) to see what the GADT gained.

For a fuller sequence through every chapter, follow the [advanced OCaml learning
path](advanced-ocaml-learning-path.md).

## Tools

- Hover in an editor with `ocaml-lsp-server`: inferred types are not written in
  `.ml` files.
- `#show Module.name;;` in `utop` prints a type or signature.
- `dune describe pp <file>.ml` prints a file after PPX rewriting.

# PPX development tutorial: inspect the AST and rewrite it

This is a hands-on tutorial for the core PPX development loop:

```text
write a tiny source example
        ↓
print the parsed AST
        ↓
identify the node and payload shape
        ↓
match that shape with Ast_pattern
        ↓
construct the replacement AST
        ↓
print the preprocessed source
        ↓
compile and test its behavior
```

The emphasis is deliberately on seeing what the parser produced and seeing
what the PPX returned. Once those two representations are visible, PPX
development becomes much less mysterious.

For the broader architecture of derivers and the PPXs already used by this
repository, also read [PPX rewriting and extension development](ppx-guide.md).

## 1. Source code is converted into an AST

The compiler does not initially understand a source file as types, functions,
and modules in the semantic sense. Parsing first produces a tree of syntax
nodes.

Consider this file:

```ocaml
type request = {
  title : string [@min_length 1];
}
[@@deriving validate]

let answer = 40 + 2
```

Save experiments like this outside a library's normal source directories so
Dune does not accidentally include them in the application.

### Print the raw parsed AST

Use the compiler's `-dparsetree` option and stop immediately after parsing:

```sh
ocamlc -stop-after parsing -dparsetree sample.ml
```

The compiler writes the tree to standard error. Redirect it when searching or
saving it:

```sh
ocamlc -stop-after parsing -dparsetree sample.ml 2>&1 | less
```

An abbreviated part of the output is:

```text
structure_item
  Pstr_type Rec
  [
    type_declaration "request"
      attribute "deriving"
        Pstr_eval
          Pexp_ident "validate"
      ptype_kind =
        Ptype_record
          [
            attribute "min_length"
              Pstr_eval
                Pexp_constant
                  PConst_int (1, None)
            "title"
            core_type
              Ptyp_constr "string" []
          ]
  ]
```

This tells us exactly where to look in `Ppxlib`:

| Source syntax | Relevant AST node |
|---|---|
| `type request = ...` | `Pstr_type` and `type_declaration` |
| `{ title : ... }` | `Ptype_record` and `label_declaration` |
| `string` | `Ptyp_constr` |
| `[@min_length 1]` | an attribute with a structure payload |
| `1` | `Pexp_constant` / `PConst_int` |
| `[@@deriving validate]` | the `deriving` attribute on the type declaration |
| `40 + 2` | `Pexp_apply` with the identifier `+` and two arguments |

The raw tree is verbose, but it is the best answer to “what does this syntax
look like to a PPX?” Do not guess an AST shape when the compiler can print it.

### Print normalized source

The companion `-dsource` option prints the parsed tree back as OCaml:

```sh
ocamlc -stop-after parsing -dsource sample.ml
```

This output is easier to read but does not expose constructor names. Use:

- `-dparsetree` to discover which constructors to match.
- `-dsource` to check how a tree corresponds to readable OCaml.

## 2. Decide on a very small rewrite

We will implement an expression extension named `twice`:

```ocaml
let result = [%twice expensive_computation ()]
```

It will expand to code equivalent to:

```ocaml
let generated_value = expensive_computation () in
generated_value + generated_value
```

The temporary binding matters. Expanding directly to `expression + expression`
would evaluate an effectful expression twice.

This extension is intentionally simple, but it exercises the complete PPX
workflow: payload parsing, AST construction, source locations, registration,
inspection, and testing.

## 3. Print the extension node before writing the PPX

Create another tiny source file:

```ocaml
let result = [%twice compute ()]
```

Now print it:

```sh
ocamlc -stop-after parsing -dparsetree use_twice.ml 2>&1 | less
```

The important shape is approximately:

```text
Pexp_extension
  "twice"
  PStr
    Pstr_eval
      Pexp_apply
        Pexp_ident "compute"
        ...
```

An expression extension carries its payload as a structure. Even though the
payload looks like an expression in source code, the outer representation is
roughly `PStr [Pstr_eval expression]`. This is why PPX code should use
`Ast_pattern.single_expr_payload` instead of manually unpacking several nested
constructors.

## 4. Create the PPX library

Create `ppx/ppx_twice.ml`:

```ocaml
open Ppxlib

let expand ~loc ~path:_ expression =
  let open Ast_builder.Default in
  let variable = "generated_value" in
  pexp_let ~loc Nonrecursive
    [ value_binding ~loc
        ~pat:(pvar ~loc variable)
        ~expr:expression ]
    (pexp_apply ~loc
       (evar ~loc "+")
       [ Nolabel, evar ~loc variable;
         Nolabel, evar ~loc variable ])

let extension =
  Extension.declare "twice"
    Extension.Context.expression
    Ast_pattern.(single_expr_payload __)
    expand

let () =
  Driver.register_transformation "ppx_twice"
    ~extensions:[ extension ]
```

Then add the Dune stanza:

```lisp
(library
 (name ppx_twice)
 (kind ppx_rewriter)
 (libraries ppxlib))
```

Enable it in the consuming library:

```lisp
(preprocess
 (pps ppx_twice))
```

### Reading the declaration from the outside inward

```ocaml
Extension.declare "twice"
```

registers the syntax name used after `%`.

```ocaml
Extension.Context.expression
```

means the extension may appear where an expression is expected. Ppxlib also
supports contexts such as structure items, module expressions, core types, and
patterns.

```ocaml
Ast_pattern.(single_expr_payload __)
```

matches the payload shape discovered with `-dparsetree`. The `__` capture is
passed to `expand` as an `expression`.

```ocaml
expand ~loc ~path expression
```

returns the replacement expression. The original `Pexp_extension` node is
removed and the returned AST is inserted in its place. Ppxlib supplies `loc`
for the extension point and `path` for the enclosing module path.

## 5. Understand the generated AST

The expansion above builds this tree:

```text
Pexp_let Nonrecursive
├── value_binding
│   ├── Ppat_var "generated_value"
│   └── <captured payload expression>
└── Pexp_apply
    ├── Pexp_ident "+"
    ├── Pexp_ident "generated_value"
    └── Pexp_ident "generated_value"
```

The builder calls correspond directly to constructors:

| Builder | Resulting syntax | Main AST constructor |
|---|---|---|
| `pvar` | variable pattern | `Ppat_var` |
| `evar` | variable expression | `Pexp_ident` |
| `value_binding` | `pattern = expression` | `value_binding` record |
| `pexp_let` | `let ... in ...` | `Pexp_let` |
| `pexp_apply` | function application | `Pexp_apply` |

Use `Ast_builder.Default` instead of manually creating Parsetree records. The
builders fill fields required by the current compiler AST and reduce breakage
across compiler versions.

## 6. Inspect the rewritten source

Once Dune knows about the PPX, print the source after preprocessing:

```sh
dune describe pp path/to/use_twice.ml
```

Look for output similar to:

```ocaml
let result =
  let generated_value = compute () in
  generated_value + generated_value
```

This is the most useful PPX debugging command in a Dune project. It answers:

- Did Dune actually run my PPX?
- Did my pattern capture the intended payload?
- What identifiers and module paths did I generate?
- Did another PPX run before or after mine?
- Is the rewritten program valid OCaml?

For this repository, inspect the real DTO expansion with:

```sh
dune describe pp lib/web/todo_dto.ml
```

Search the result for:

```text
create_request_of_yojson
create_request_openapi_schema
validate_create_request
```

Those definitions are generated by three separate derivers attached to the
same type declaration.

## 7. Use metaquot when builders become noisy

`Ast_builder` is explicit and reliable, but large generated expressions can be
difficult to read. `ppxlib.metaquot` lets PPX implementation code quote OCaml
syntax as an AST.

Add it to the PPX implementation's preprocessing dependencies:

```lisp
(library
 (name ppx_twice)
 (kind ppx_rewriter)
 (libraries ppxlib)
 (preprocess
  (pps ppxlib.metaquot)))
```

The expansion can then be written as:

```ocaml
let expand ~loc ~path:_ expression =
  [%expr
    let generated_value = [%e expression] in
    generated_value + generated_value]
```

Inside a quoted expression:

- `[%expr ...]` constructs an expression AST.
- `[%e expression]` splices an existing expression AST.
- `[%pat? ...]` constructs a pattern AST.
- `[%type: ...]` constructs a core-type AST.

Metaquot is often the fastest way to express a known output shape. Raw
`Ast_builder` remains useful when the structure is highly dynamic.

## 8. Print nodes from inside the PPX

Sometimes the full file expansion is too large. During development, print only
the captured node:

```ocaml
let expand ~ctxt expression =
  Format.eprintf "captured expression:@.%a@.@."
    Pprintast.expression expression;
  (* return replacement AST *)
```

`Pprintast.expression` prints readable OCaml. Similar printers exist for
patterns, core types, structures, and signatures.

Use this only as temporary debugging output. PPX output on standard error can
make builds noisy and may break build rules that require preprocessors to be
silent.

If readable output is insufficient, return to a minimal scratch file and use
`ocamlc -dparsetree`. That raw dump is usually clearer than adding a custom raw
AST printer to the PPX.

## 9. Locations are part of correctness

Every AST node has a source location. An `Extension.declare` expander receives
the extension point's location directly:

```ocaml
let expand ~loc ~path:_ payload =
  (* build the replacement with [loc] *)
```

For a deriving plugin, use:

```ocaml
let loc = Expansion_context.Deriver.derived_item_loc ctxt
```

When rejecting input, point at the specific invalid node:

```ocaml
Location.raise_errorf ~loc:core_type.ptyp_loc
  "twice: expected an integer expression"
```

Good locations ensure compiler errors point to the user's annotation or type,
not to an unrelated generated definition.

Generated identifiers also introduce hygiene concerns. A fixed name such as
`generated_value` might shadow a user's binding in some expansions. For real
extensions, generate a name unlikely to collide or structure the expansion so
that capture cannot change meaning. Ppxlib utilities and local modules can help
when more sophisticated hygiene is required.

## 10. Rewrite existing nodes with an AST mapper

An extension replaces an explicit marker. Sometimes a PPX must traverse normal
syntax and rewrite matching nodes. Ppxlib provides `Ast_traverse.map`:

```ocaml
open Ppxlib

class rewrite_zero = object
  inherit Ast_traverse.map as super

  method! expression expression =
    match expression.pexp_desc with
    | Pexp_constant (Pconst_integer ("0", None)) ->
        Ast_builder.Default.eint ~loc:expression.pexp_loc 1
    | _ -> super#expression expression
end

let implementation structure =
  (new rewrite_zero)#structure structure

let () =
  Driver.register_transformation "rewrite_zero"
    ~impl:implementation
```

The call to `super#expression` is essential: it recursively visits child
expressions. Returning an unmatched node directly would stop traversal below
that node.

Broad implicit rewrites can be surprising and interfere with other PPXs.
Prefer explicit extensions or derivers unless rewriting ordinary syntax is the
clear intended behavior.

## 11. Develop a deriver using the same loop

A deriver receives type declarations rather than an expression payload, but
the workflow is identical.

Start with a small declaration:

```ocaml
type point = { x : int; y : int } [@@deriving fields_count]
```

Print the parsed AST and locate:

```text
Pstr_type
  type_declaration "point"
    Ptype_record [label_declaration "x"; label_declaration "y"]
```

Define the desired output first:

```ocaml
let point_fields_count = 2
```

Print that output's AST too:

```sh
ocamlc -stop-after parsing -dparsetree desired_output.ml
```

Now the implementation becomes a translation between two known shapes:

```text
input:  type_declaration with Ptype_record fields
output: Pstr_value binding <type>_fields_count to List.length fields
```

Register it with:

```ocaml
Deriving.add "fields_count"
  ~str_type_decl:(Deriving.Generator.V2.make_noarg generate)
|> Deriving.ignore
```

Then inspect the result:

```sh
dune describe pp path/to/point.ml
```

This “print input AST, print desired output AST, translate between them” method
is the most reliable way to develop a new deriver.

## 12. Test the rewrite, not only the PPX process

A useful test checks observable behavior:

```ocaml
let calls = ref 0

let compute () =
  incr calls;
  21

let result = [%twice compute ()]

let () =
  assert (result = 42);
  assert (!calls = 1)
```

This catches the semantic bug that would arise from expanding to
`compute () + compute ()`.

Also test invalid syntax with a compile-failure test. A PPX should reject bad
payloads during compilation with a located, actionable message rather than
generating code that fails later with an obscure type error.

For stable output contracts, expect tests can be helpful. However, avoid
snapshotting enormous raw ASTs. Prefer a small normalized expansion or a test
of the generated function/value.

## 13. Common failure modes

### “Uninterpreted extension”

The PPX is not enabled for the consuming Dune stanza, its registered name does
not match the source syntax, or the PPX library failed to load.

Check the `pps` list and run `dune describe pp` on the exact source file.

### Attribute is ignored

The attribute may be attached to a different AST node than expected. For
example, these placements are not always equivalent:

```ocaml
title : string [@rule]
title : (string[@rule]) option
title : string option [@rule]
```

Print each form with `-dparsetree` and check whether the attribute belongs to
the `label_declaration`, inner `core_type`, or outer `core_type`.

### Generated name is unbound

Inspect the expanded source. The PPX may have generated an incorrect module
path, or the generated code may require a runtime library missing from Dune's
`libraries` field.

### Pattern unexpectedly stops matching after an OCaml upgrade

Print the same minimal source with the new compiler's `-dparsetree`. AST
constructors evolve. This repository's `validate` patch changed function
matching from `Pexp_fun` to `Pexp_function` for OCaml 5.4.

### Rewrite works but changes program behavior

Check evaluation count, evaluation order, variable capture, exception behavior,
and warning locations. A syntactically correct expansion is not necessarily a
semantically correct one.

## 14. The practical PPX loop

For each new feature, repeat this short cycle:

1. Put only the relevant source syntax in a scratch `.ml` file.
2. Run `ocamlc -stop-after parsing -dparsetree` on it.
3. Write the exact OCaml code you want to generate in a second file.
4. Print that file's AST too.
5. Match the input with `Ast_pattern` or a narrow constructor match.
6. Build the output with `Ast_builder` or metaquot.
7. Run `dune describe pp` on the real consuming module.
8. Compile and test runtime behavior.
9. Add a negative test for malformed input.
10. Remove temporary PPX debug printing.

The essential habit is simple: never design a rewrite from memory. Print the
input tree, print the desired output tree, and implement the smallest
translation between those two concrete shapes.

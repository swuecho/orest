# PPX rewriting and extension development

This guide explains what an OCaml PPX does, how PPX derivers work, and how to
write, register, inspect, and test a PPX extension. It uses the two derivers in
this repository as concrete examples:

- `ppx_openapi_schema`, implemented in
  `support/ppx_openapi_schema/ppx_openapi_schema.ml`.
- `validate`, vendored under `vendor/validate` with an OCaml 5.4 compatibility
  patch.

For a step-by-step workflow focused specifically on printing the parsed AST and
observing rewrites, see
[PPX development tutorial: inspect the AST and rewrite it](ppx-rewriting-tutorial.md).

## What PPX is

The OCaml compiler parses source code into an abstract syntax tree (AST) before
it type-checks the program. A PPX is a program that receives this parsed AST and
returns a rewritten AST. The compiler then type-checks the rewritten result.

The important consequence is that PPX runs at compile time, not at request
time. Generated validators and schema values are ordinary OCaml code at
runtime. PPX does not provide runtime reflection.

For example:

```ocaml
type create_request = {
  title : string [@custom non_blank];
}
[@@deriving of_yojson, openapi_schema, validate]
```

contains three deriving requests. Conceptually, preprocessing turns it into
the original type plus generated definitions similar to:

```ocaml
let create_request_of_yojson = (* generated JSON decoder *)

let create_request_openapi_schema =
  `Assoc
    [ ("type", `String "object");
      ("properties",
       `Assoc [ ("title", `Assoc [ ("type", `String "string") ]) ]);
      ("required", `List [ `String "title" ]);
      ("additionalProperties", `Bool false) ]

let validate_create_request value =
  (* generated calls to the validators declared on each field *)
```

The exact generated implementation is more defensive and preserves structured
validation errors, but it is still normal OCaml code.

## Extensions, attributes, and derivers

PPX syntax appears in several forms:

```ocaml
[%extension expression]
[%%extension structure_item]
value [@attribute payload]
type t = ... [@@attribute payload]
[@@@floating_attribute payload]
type t = ... [@@deriving plugin]
```

This repository primarily uses deriving plugins and field attributes:

```ocaml
type request = {
  title : string [@custom non_blank];
}
[@@deriving validate]
```

Here, `validate` selects a registered deriver. The `custom` attribute supplies
configuration consumed by that deriver. An attribute has no behavior by
itself; a PPX must explicitly declare or inspect it.

## How Dune runs the PPX

The web library enables its preprocessors in `lib/web/dune`:

```lisp
(preprocess
 (pps ppx_deriving_yojson ppx_openapi_schema ppx_derive_validate))
```

Dune builds the PPX drivers, combines the selected transformations, and runs
the driver before compiling each source module in the library. Runtime modules
referenced by generated code must also be listed as normal library
dependencies. For example, generated validation code calls the `Validate`
module, so the web library depends on `validate` as well as enabling
`ppx_derive_validate`.

The two pieces have different roles:

```text
ppx_derive_validate  -> compile-time AST transformation
validate             -> runtime functions and validation-error types
```

## Anatomy of `ppx_openapi_schema`

The local OpenAPI deriver has four main responsibilities.

### 1. Inspect the source type

`schema_of_type` pattern-matches on `core_type.ptyp_desc`:

```ocaml
match core_type.ptyp_desc with
| Ptyp_constr ({ txt = Lident "string"; _ }, []) -> ...
| Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) -> ...
| Ptyp_constr ({ txt = Lident "list"; _ }, [ item ]) -> ...
| _ -> Location.raise_errorf ...
```

`Ptyp_constr` represents a named type application. Its long identifier names
the constructor and its list contains type arguments. Thus `string` has no type
arguments, while `string option` is the `option` constructor with `string` as
its one argument.

Unsupported syntax produces a compiler error at the source location. This is
preferable to silently emitting an incorrect schema.

### 2. Read attributes

The deriver inspects `pld_attributes` on each record field. It currently
recognizes JSON names such as:

```ocaml
field : string [@key "externalName"]
```

and default markers such as `[@default ...]`. Options and fields with defaults
are excluded from the schema's `required` array.

For a new PPX, prefer `Ppxlib.Attribute.declare` with an `Ast_pattern` over
manually decoding `attr_payload`. Declared attributes receive validation,
context checking, unused-attribute reporting, and better interoperability.

### 3. Construct generated OCaml

`expression_of_json` uses `Ast_builder.Default` to build an expression that
calls `Yojson.Safe.from_string` with a compile-time-produced JSON string:

```ocaml
Ast_builder.Default.pexp_apply ~loc function_expression arguments
```

AST builders are safer than constructing Parsetree records manually. Every
generated node should use a meaningful `loc`, normally obtained from the
derivation context, so compiler errors point back to the user's declaration.

### 4. Register the deriver

The final registration is:

```ocaml
Deriving.add "openapi_schema"
  ~str_type_decl:(Deriving.Generator.V2.make_noarg structure)
|> Deriving.ignore
```

The string is the name accepted by `[@@deriving openapi_schema]`.
`str_type_decl` generates structure items for `.ml` files. A production deriver
that is exposed through `.mli` files should normally register `sig_type_decl`
as well, generating declarations such as:

```ocaml
val create_request_openapi_schema : Yojson.Safe.t
```

## Anatomy of the `validate` deriver

The validation PPX follows the same overall process but generates functions.
For each type named `request`, it creates `validate_request`.

The implementation generator:

1. Receives the group of type declarations.
2. Determines whether generated validators must be recursive.
3. Dispatches records, variants, and abstract aliases to specialized builders.
4. Generates a value binding whose input is constrained to the source type.
5. Registers both structure and signature generators under `validate`.

Attributes are declared with an expected context and payload pattern. A numeric
attribute is conceptually declared like this:

```ocaml
Attribute.declare
  "ppx_derive_validate.min_length"
  Attribute.Context.core_type
  Ast_pattern.(single_expr_payload (eint __))
  Fun.id
```

The PPX then uses `Attribute.get` on a field or core type and emits a call to a
runtime function such as `Validate.validate_min_length`.

The generated validator returns the original value on success:

```ocaml
'a -> ('a, Validate.validation_error) result
```

In this application, `Validate_adapter.result` converts the package's nested
errors into the existing flat `Validation.error list`. DTO validation can then
map the checked transport record into a domain command:

```ocaml
let validate_create request =
  validate_create_request request
  |> Validate_adapter.result
  |> Result.map dto_to_command
```

## Writing a new deriving extension

The following minimal deriver generates `<type>_name`, a string containing the
source type's name.

Create `ppx/ppx_type_name.ml`:

```ocaml
open Ppxlib

let generated_name type_name = type_name ^ "_name"

let structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  List.map
    (fun declaration ->
      let type_name = declaration.ptype_name.txt in
      Ast_builder.Default.pstr_value ~loc Nonrecursive
        [ Ast_builder.Default.value_binding ~loc
            ~pat:
              (Ast_builder.Default.pvar ~loc
                 (generated_name type_name))
            ~expr:(Ast_builder.Default.estring ~loc type_name) ])
    declarations

let signature ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  List.map
    (fun declaration ->
      Ast_builder.Default.psig_value ~loc
        (Ast_builder.Default.value_description ~loc
           ~name:
             { loc;
               txt = generated_name declaration.ptype_name.txt }
           ~type_:(Ast_builder.Default.ptyp_constr ~loc
                    { loc; txt = Lident "string" } [])
           ~prim:[]))
    declarations

let () =
  Deriving.add "type_name"
    ~str_type_decl:(Deriving.Generator.V2.make_noarg structure)
    ~sig_type_decl:(Deriving.Generator.V2.make_noarg signature)
  |> Deriving.ignore
```

Register its build stanza in `ppx/dune`:

```lisp
(library
 (name ppx_type_name)
 (kind ppx_rewriter)
 (libraries ppxlib))
```

Enable it for a consuming library:

```lisp
(preprocess
 (pps ppx_type_name))
```

It can then be used as:

```ocaml
type user = { id : int } [@@deriving type_name]

let () = assert (user_name = "user")
```

## Adding a field attribute

Declare attributes through `Ppxlib.Attribute` and namespace their internal
names to avoid collisions:

```ocaml
let description =
  Attribute.declare
    "type_name.description"
    Attribute.Context.label_declaration
    Ast_pattern.(single_expr_payload (estring __))
    Fun.id
```

Retrieve it from a record field:

```ocaml
match Attribute.get description field with
| None -> field.pld_name.txt
| Some text -> text
```

The source syntax may use the suffix when it is unambiguous:

```ocaml
name : string [@description "Public display name"]
```

Use distinct, namespaced declarations internally even when exposing concise
source syntax.

## Choosing the correct extension point

Use a deriving plugin when generated definitions naturally correspond to a
type declaration:

```ocaml
type t = ... [@@deriving validate]
```

Use an expression extension when a single expression should expand in place:

```ocaml
let schema = [%schema: request]
```

Use a structure extension when an extension should generate one or more module
items:

```ocaml
[%%routes_from endpoints]
```

Prefer ordinary functions when the behavior does not require access to source
syntax or type declarations. PPX increases build complexity and compiler-version
sensitivity, so code generation should provide a clear reduction in repeated,
error-prone code.

## Inspecting generated output

Dune can show the source after PPX expansion:

```sh
dune describe pp lib/web/todo_dto.ml
```

This is the fastest way to answer questions such as:

- What function name was generated?
- Which runtime module does the generated code call?
- Was an attribute attached to the record field or the inner core type?
- Did multiple derivers interact as expected?

The output can be large. Search for the generated name, for example
`validate_create_request` or `create_request_openapi_schema`.

## Testing a PPX

Test at three levels.

### Generated behavior

Compile a small annotated type and call the generated definition. The vendored
validation PPX does this in `vendor/validate/compat_test`:

```ocaml
type request = {
  title : string [@custom non_blank];
}
[@@deriving validate]

let () =
  assert (Result.is_error (validate_request { title = " " }))
```

### Output contract

Application tests should assert the externally relevant generated value. The
OpenAPI tests inspect required fields and properties rather than matching the
entire implementation AST.

### Compile-time failures

For unsupported syntax and malformed attributes, add negative tests that
expect a compiler error. Error messages should use `Location.raise_errorf`
with the location of the invalid source node.

Run the isolated validation compatibility test with:

```sh
dune runtest vendor/validate/compat_test
```

## Compatibility across OCaml versions

PPX code depends on the compiler AST, which changes between OCaml releases.
`ppxlib` provides migrations and stable helper APIs, but direct pattern matches
on AST constructors can still require updates.

The vendored `validate` 1.1.0 release matched function expressions using the
old `Pexp_fun` constructor. OCaml 5.4 represents them with `Pexp_function`, so
the compatibility patch changes the match to:

```ocaml
| { pexp_desc = Pexp_function _; _ } -> Func expression
```

To reduce future migration work:

- Prefer `Ast_builder`, `Ast_pattern`, and `Attribute.declare`.
- Minimize direct construction of Parsetree records.
- Keep generated-code behavior tests small and fast.
- Test supported OCaml and `ppxlib` versions in CI.
- Pin or vendor a PPX when upstream dependency constraints would otherwise
  force unrelated compiler and toolchain downgrades.

## Practical checklist

When adding or modifying a PPX:

1. Decide whether a deriver, expression extension, or normal function is the
   right abstraction.
2. Define the generated public names and types first.
3. Parse attributes with declared contexts and `Ast_pattern`.
4. Reject unsupported input with a located compiler error.
5. Generate nodes with `Ast_builder` and meaningful locations.
6. Register both implementation and interface generators when appropriate.
7. Add the PPX to Dune's `pps` list and its runtime library to `libraries`.
8. Inspect the expansion with `dune describe pp`.
9. Test successful generation, runtime behavior, and compile-time errors.
10. Verify against the repository's supported OCaml and `ppxlib` versions.

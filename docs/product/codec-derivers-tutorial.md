# Request and response codecs, step by step

An endpoint never touches JSON directly. It takes a **request codec** that turns a body
into the value its handler receives, and a **response codec** that turns the handler's
value back into JSON. The OpenAPI schema comes from the same declaration, so the
document and the code cannot disagree. Two derivers write those codecs from an OCaml
record:

- `[@@deriving response_codec]` on a type `widget` emits `widget_response`;
- `[@@deriving request_codec]` on a type `create_widget` emits `create_widget_codec`.

This page builds both up one feature at a time. Every OCaml block on it is extracted in
order into one program, compiled, and run by `make docs-examples` (and so by
`make check`), so each status code and JSON body shown here is asserted, not
described. It needs no database.

## Setup

The library that holds the types preprocesses with both PPXs, as `starter/src/dune`
does:

```lisp
(preprocess
 (pps ppx_deriving_yojson orest-web.ppx_openapi_schema))
```

The examples open the framework and its test helpers:

```ocaml
open Orest_web
open Orest_web_testing
```

## 1. A response type

```ocaml
type note = { id : int; title : string; pinned : bool }
[@@deriving response_codec]
```

That one line derives four values:

| Value | What it is |
| --- | --- |
| `note_to_yojson`, `note_of_yojson` | the JSON conversion (from `ppx_deriving_yojson`) |
| `note_openapi_schema` | the JSON Schema of the record |
| `note_response` | the codec an endpoint takes: encoder, decoder, and schema together |

A server encodes with the codec; a client decodes the same wire value with it:

```ocaml
let () =
  let json =
    Api_codec.Response.encode note_response { id = 1; title = "Groceries"; pinned = false }
  in
  assert (
    json = `Assoc [ ("id", `Int 1); ("title", `String "Groceries"); ("pinned", `Bool false) ]);
  assert (Api_codec.Response.decode note_response json = Ok { id = 1; title = "Groceries"; pinned = false })
```

The schema lists every field as required, with its JSON type:

```ocaml
let () =
  match Api_codec.Response.schema note_response with
  | `Assoc fields ->
      assert (List.assoc "type" fields = `String "object");
      assert (
        List.assoc "required" fields
        = `List [ `String "id"; `String "title"; `String "pinned" ])
  | _ -> assert false (* hygiene: allow — the schema of a record is an object *)
```

## 2. Shape the wire

Attributes rename fields and name the schema, without changing the OCaml record:

- `[@@openapi.rename_all "camelCase"]` writes `created_by` as `createdBy`;
- `[@key "..."]` on one field picks its JSON name;
- `[@@openapi.component "Name"]` registers the schema as a named component, so the
  OpenAPI document (and a generated client) refers to it by name;
- an `option` field is encoded as `null` when it is `None`.

```ocaml
type entry = {
  entry_id : int;
  created_by : string;
  summary : string option;
  kind : string; [@key "type"] [@check "'config' | 'template' | 'prompt'"]
}
[@@deriving response_codec]
[@@openapi.component "Entry"]
[@@openapi.rename_all "camelCase"]

let () =
  let json =
    Api_codec.Response.encode entry_response
      { entry_id = 7; created_by = "ada"; summary = None; kind = "config" }
  in
  assert (
    json
    = `Assoc
        [
          ("entryId", `Int 7);
          ("createdBy", `String "ada");
          ("summary", `Null);
          ("type", `String "config");
        ])
```

`[@check "'config' | ..."]` documents the closed set as a string `enum`, so a generated TypeScript client gets the
union `'config' | 'template' | 'prompt'` instead of `string`.

## 3. Respond with a domain value

A handler usually returns an application value, not the wire record. Keep the wire
type as it is and adapt the domain value on the way in with `contramap`; the schema
does not change:

```ocaml
module Note = struct
  type t = { id : int; title : string; pinned : bool; owner_password_hash : string }
end

let note_of_domain (note : Note.t) : note =
  { id = note.id; title = note.title; pinned = note.pinned }

let note_codec = Api_codec.Response.contramap note_of_domain note_response
```

Nothing the wire record does not name can leak: `owner_password_hash` has no field to
go into. Collections and envelopes compose on top:

```ocaml
let notes_codec = Api_codec.Response.list note_codec
let wrapped_note_codec = Api_codec.Response.wrap ~key:"note" note_codec

let () =
  let note : Note.t = { id = 2; title = "Plan"; pinned = true; owner_password_hash = "x" } in
  (* The domain value carries the hash; its encoding below has no field for it. *)
  assert (note.owner_password_hash = "x");
  assert (
    Api_codec.Response.encode wrapped_note_codec note
    = `Assoc
        [ ("note", `Assoc [ ("id", `Int 2); ("title", `String "Plan"); ("pinned", `Bool true) ]) ]);
  match Api_codec.Response.encode notes_codec [ note ] with
  | `List [ _ ] -> ()
  | _ -> assert false (* hygiene: allow — a one-element list encodes as one item *)
```

`Api_codec.Response.page` does the same for a cursor-paginated list.

## 4. A request type

```ocaml
type note_input = { title : string; pinned : bool option [@default None] }
[@@deriving request_codec]
```

`request_codec` derives `note_input_to_yojson`, a **strict** `note_input_of_yojson`
(an unknown field is an error, not silently ignored), `note_input_openapi_schema`, and
`note_input_codec`. `[@default None]` makes `pinned` optional: a body without it
decodes to `None`. Without the attribute, a missing `option` field is an error
(an explicit `null` is still accepted as `None`):

```ocaml
type strict_input = { subtitle : string option } [@@deriving request_codec]

let () =
  let decode json = Api_codec.Request.decode strict_input_codec (Api_codec.Request.Json json) in
  assert (Result.is_error (decode (`Assoc [])));
  assert (decode (`Assoc [ ("subtitle", `Null) ]) = Ok { subtitle = None })
```

Put the codec on an endpoint and send it requests. The handler echoes what it
received:

```ocaml
let create_note =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~operation_id:"createNote" ~body:note_input_codec
       ~response:(Response.json ~status:`Created note_response)
       ~security:Authentication.Security.public
       Route.(root / "notes"))
    (fun () (input : note_input) ->
      App_effect.return
        { id = 1; title = input.title; pinned = Option.value input.pinned ~default:false })

let send endpoints json =
  let handler =
    Orest_web_runtime.Router.router (Orest_web_runtime.Router.routes endpoints)
  in
  Http_harness.send handler ~method_:`POST ~json "/notes"

let () =
  let reply = send [ create_note ] {|{"title":"Groceries"}|} in
  Http_assert.status 201 reply;
  Http_assert.json
    (`Assoc [ ("id", `Int 1); ("title", `String "Groceries"); ("pinned", `Bool false) ])
    reply
```

A body that does not match the record's **structure** is a `400`: it is not JSON, a
field has the wrong JSON type, a required field is missing, or a field is unknown. The
handler does not run:

```ocaml
let () =
  Http_assert.status 400 (send [ create_note ] {|not json|});
  Http_assert.status 400 (send [ create_note ] {|{"title":3}|});
  Http_assert.status 400 (send [ create_note ] {|{}|});
  Http_assert.status 400 (send [ create_note ] {|{"title":"x","colour":"red"}|})
```

The answer names each field by its JSON key and says what is wrong with it, under
`details` as a `422` does, so a misspelled key is reported as both missing and unknown:

```ocaml
let () =
  Http_assert.json
    (Yojson.Safe.from_string
       {|{"error":"title is required, titel is not an allowed property",
          "code":"malformed_body",
          "details":[{"field":"title","message":"is required"},
                     {"field":"titel","message":"is not an allowed property"}]}|})
    (send [ create_note ] {|{"titel":"x"}|})
```

## 5. Constrain fields

A body that has the right structure but the wrong **values** is a `422` naming each
field, so a form can show the message next to its input. The cheapest rules are the
schema's own, written with `[@check "..."]` as an [ArkType](https://arktype.io)
definition of the field's value:

| `[@check "..."]` | JSON Schema |
| --- | --- |
| `"1 <= string <= 20"`, `"string == 8"` | `minLength` / `maxLength` (code points) |
| `"0 < number <= 10"` | `exclusiveMinimum` / `maximum` |
| `"string[] <= 5"` | `maxItems` |
| `"string.email"`, `{\|/^[a-z]+$/\|}` | a checked `pattern` |
| `"number % 5"` | `multipleOf` |
| `"'draft' \| 'published'"` | `enum` |
| `"string >= 1 & string.alphanumeric"` | both: `&` intersects |

The subject agrees with the OCaml type (`string`, `number` for `int` and `float`,
`string[]` for a `string list`), and a rule that contradicts it or can never hold is a
PPX error at the field. [`[@check]` in ArkType syntax](check-syntax.md) is the full
reference: every term, its message, the compile errors, and the differences from
ArkType.

The rules are documented in the schema and checked before the handler runs, and the
errors of independent fields accumulate:

```ocaml
type tag_input = {
  label : string; [@check "1 <= string <= 20"]
  weight : int; [@check "1 <= number <= 10"]
}
[@@deriving request_codec]

let create_tag =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~operation_id:"createTag" ~body:tag_input_codec
       ~response:(Response.no_content ()) ~security:Authentication.Security.public
       Route.(root / "notes"))
    (fun () (_ : tag_input) -> App_effect.return ())

let () =
  Http_assert.status 204 (send [ create_tag ] {|{"label":"home","weight":3}|});
  let reply = send [ create_tag ] {|{"label":"","weight":11}|} in
  Http_assert.status 422 reply;
  Http_assert.validation ~field:"label" "is shorter than the minimum length (0 vs 1)" reply;
  Http_assert.validation ~field:"weight" "is above the maximum (11 vs 10)" reply
```

The `422` body, in the error policy's default format, names both fields:

```json
{
  "error": "label is shorter than the minimum length (0 vs 1), weight is above the maximum (11 vs 10)",
  "code": "invalid_input",
  "details": [
    { "field": "label", "message": "is shorter than the minimum length (0 vs 1)" },
    { "field": "weight", "message": "is above the maximum (11 vs 10)" }
  ]
}
```

## 6. Parse fields into domain types

A rule the schema cannot express goes on the field. The handler then receives the
parsed type, and the derived wire record (what the JSON decoder reads) keeps the plain
JSON type. A field carries at most one of these:

- `[@validate rule]`: `rule : field:string -> 'a -> 'b Validation.t` checks (and may
  convert) the field's JSON value, such as a rule built with `Validation.string`;
- `[@parse f]`: `f : string -> ('a, string) result` parses a string field into a domain
  type; its error message becomes the field's `422`;
- `[@wire M]`: the same as `[@parse]` with `M.of_yojson`, and the field's schema is
  `M.t_openapi_schema`, for a domain type that already describes itself.

These work on a plain field, an `option`, or a list (`[@validate]` not on a list).

```ocaml
module Slug = struct
  type t = string

  let parse value =
    if String.length value > 0 && String.for_all (fun c -> c = '-' || (c >= 'a' && c <= 'z')) value
    then Ok value
    else Error "must be lowercase letters and dashes"
end

let trimmed_nonempty ~field value =
  Validation.string ~trim:true ~field [ (Validation.nonempty, "can't be blank") ] value

type project_input = {
  name : string; [@validate trimmed_nonempty]
  slug : Slug.t; [@parse Slug.parse]
  tags : Slug.t list; [@parse Slug.parse] [@default []]
}
[@@deriving request_codec]

let create_project =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~operation_id:"createProject" ~body:project_input_codec
       ~response:(Response.no_content ()) ~security:Authentication.Security.public
       Route.(root / "notes"))
    (fun () (input : project_input) ->
      assert (input.name = "Orest" && input.slug = "orest" && input.tags = [ "web" ]);
      App_effect.return ())

let () =
  Http_assert.status 204
    (send [ create_project ] {|{"name":"  Orest  ","slug":"orest","tags":["web"]}|});
  let reply = send [ create_project ] {|{"name":" ","slug":"Not A Slug","tags":["ok","No"]}|} in
  Http_assert.status 422 reply;
  Http_assert.validation ~field:"name" "can't be blank" reply;
  Http_assert.validation ~field:"slug" "must be lowercase letters and dashes" reply
```

The `trimmed_nonempty` rule both checks and converts: the handler sees `"Orest"`, not
`"  Orest  "`.

## 7. Rules that span fields

A rule over several fields, or a conversion into an application type, runs after every
field rule passes. Add it to the derived codec with `Api_codec.Request.and_then`; the
wire form and the schema do not change:

```ocaml
type range_input = { low : int; high : int } [@@deriving request_codec]

let range_codec =
  range_input_codec
  |> Api_codec.Request.and_then (fun (range : range_input) ->
      if range.low <= range.high then Validation.valid (range.low, range.high)
      else Validation.invalid "high" "must not be below low")

let set_range =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~operation_id:"setRange" ~body:range_codec
       ~response:(Response.no_content ()) ~security:Authentication.Security.public
       Route.(root / "notes"))
    (fun () ((low, high) : int * int) ->
      assert (low <= high);
      App_effect.return ())

let () =
  Http_assert.status 204 (send [ set_range ] {|{"low":1,"high":5}|});
  let reply = send [ set_range ] {|{"low":5,"high":1}|} in
  Http_assert.status 422 reply;
  Http_assert.validation ~field:"high" "must not be below low" reply
```

The handler's argument type is whatever the last step produces, here `int * int`.

## 8. Naming and overrides

- A type named `t` gets `response_codec` / `request_codec` rather than
  `t_response` / `t_codec`, for a module such as `Note.t`.
- Name a JSON deriver yourself only to change it: an explicit `to_yojson`,
  `of_yojson`, or `openapi_schema` entry replaces the one that would be added, so
  `[@@deriving of_yojson { strict = false }, request_codec]` gets a lenient decoder
  that ignores unknown fields:

  ```ocaml
  type lenient_input = { label : string }
  [@@deriving of_yojson { strict = false }, request_codec]

  let () =
    let body = Api_codec.Request.Json (`Assoc [ ("label", `String "a"); ("extra", `Int 1) ]) in
    assert (Api_codec.Request.decode lenient_input_codec body = Ok { label = "a" });
    assert (Result.is_error (Api_codec.Request.decode tag_input_codec body))
  ```
- A type with no codec (an error body, a nested record used only inside another) lists
  what it needs, for example `[@@deriving yojson, openapi_schema]`.

- An attribute that no deriver on the type reads is a compile error, because it would
  otherwise be dropped along with the rule it states: `[@chekc "..."]` answers
  `unknown attribute [@chekc]; did you mean [@check]?`, and `[@check]` on a
  `request_decoder` record says that `request_decoder` does not read it. Attributes of
  another deriver on the same type, and dotted ones such as `[@yojson.key]`, are left
  alone.

## Summary

| Write | You get | A bad body is |
| --- | --- | --- |
| `[@@deriving response_codec]` on `x` | `x_response`, `x_to_yojson`, `x_of_yojson`, `x_openapi_schema` | |
| `[@@deriving request_codec]` on `x` | `x_codec`, a strict `x_of_yojson`, `x_to_yojson`, `x_openapi_schema` | `400` if malformed or unknown fields |
| `[@check "1 <= string <= 20"]` and the other constraints | documented, checked rules | `422` per field |
| `[@validate rule]`, `[@parse f]`, `[@wire M]` | the handler receives the parsed type | `422` per field |
| `Api_codec.Request.and_then check` | a rule across fields, or a conversion | `422` named by `check` |
| `Api_codec.Response.contramap f` | a domain value in, the same wire schema out | |

`make new-dto name=Widget` prints a response and request pair to start from. See also
the [DTO convention](dto-convention.md), [derived boundaries](derived-boundaries.md) for
`PATCH` bodies, and the [type-indexed endpoint tutorial](type-indexed-endpoint-tutorial.md)
for routes, authentication, and query parameters.

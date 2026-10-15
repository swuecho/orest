# JSON error policies and codec helpers

Use `Error_policy.make` to keep JSON error responses and their OpenAPI
metadata together. Use `Api_codec.Request.of_module` and
`Api_codec.Response.of_module` when a DTO module bundles its JSON functions and
schema. Use `Response.contramap` to convert a domain value into a wire value
before encoding it.

The [complete runnable example](../../orest-web/examples/codec_policy_example.ml)
creates an endpoint and sends requests through it in-process. It needs no database
or listening server. From the repository root, run:

```sh
opam exec -- dune exec ./orest-web/examples/codec_policy_example.exe
```

It prints a 201 response for a valid name, 422 responses for an empty name and
malformed JSON, and an encoded collection.

## Choosing a codec

| You have | Use |
| --- | --- |
| A request DTO module (`of_yojson`, `openapi_schema`) that decodes and then validates | `Api_codec.Request.of_module (module Dto) ~validate` |
| A request body whose decoded value is already the handler value | `Api_codec.Request.of_module (module Dto) ~validate:Validation.valid` |
| A request codec from an explicit decoder rather than a module | `Api_codec.Request.make ~decode ~validate ~schema` |
| A response DTO module (`to_yojson`, `openapi_schema`) | `Api_codec.Response.of_module (module Dto)` |
| A domain value that must be converted to the wire value first | `Api_codec.Response.contramap f codec` |
| An envelope body `{key: value}` | `Api_codec.Response.wrap ~key ~component codec` |
| A collection | `Api_codec.Response.list codec` |
| A plain string | `Api_codec.Response.string` |
| An encoder not tied to a module | `Api_codec.Response.make ~encode ~schema` |

A request codec has two type parameters, `('wire, 'domain) t`, because decoding and
validation are distinct stages with distinct error statuses: a JSON decode failure is a
`400` (`malformed_body`), while a validation failure is a `422` (`invalid_input`).
`Request.decode` and `Request.validate` expose the stages separately, and the schema is
the wire schema either way, so the document matches what a client sends.

## 1. Define a request DTO and its validation

```ocaml
module Create_item = struct
  type t = { name : string }
  [@@deriving of_yojson { strict = true }, openapi_schema]
  [@@openapi.component "ExampleCreateItem"]

  let openapi_schema = t_openapi_schema

  let validate { name } =
    let name = String.trim name in
    if name = "" then Validation.invalid "name" "must not be empty"
    else Validation.valid name
end

let request_codec =
  Api_codec.Request.of_module (module Create_item) ~validate:Create_item.validate
```

The module must expose `type t`, `of_yojson`, and `openapi_schema`. The schema
PPX generates `t_openapi_schema`, so add the alias shown above. The JSON PPX
already generates `of_yojson` for `type t`.

Decoding yields a wire record. Validation then yields a trimmed string, so the
handler receives a string as its body argument. An invalid value
never reaches the handler. Strict decoding rejects unknown JSON fields.

When the wire value needs no further validation or conversion, pass
`~validate:Validation.valid`. This still runs the JSON decoder.

## 2. Convert domain values before encoding

```ocaml
module Item = struct
  type t = { id : int; name : string }
  [@@deriving to_yojson, openapi_schema]
  [@@openapi.component "ExampleItem"]

  let openapi_schema = t_openapi_schema
  let of_domain (id, name) = { id; name }
end

let item_codec =
  Api_codec.Response.of_module (module Item)
  |> Api_codec.Response.contramap Item.of_domain

let response_codec =
  Api_codec.Response.wrap ~key:"item" ~component:"ExampleItemResponse" item_codec
```

`of_module` initially encodes `Item.t`. `contramap Item.of_domain` adapts it to
encode an `int * string`, retaining the same wire schema. Encoding `(1,
"Notebook")` with `response_codec` produces:

```json
{"item":{"id":1,"name":"Notebook"}}
```

For a collection, compose the same resource codec:

```ocaml
let collection_codec =
  Api_codec.Response.(wrap ~key:"items" (list item_codec))
```

The input is now an `(int * string) list`. Both the JSON array and its envelope
are reflected in the schema. `contramap` changes the input type; it does not
validate values or change the public JSON shape.

## 3. Declare an error policy once

```ocaml
module Error_body = struct
  type t = { message : string }
  [@@deriving to_yojson, openapi_schema]
  [@@openapi.component "ExampleError"]

  let json message = to_yojson { message }
end

let policy =
  Error_policy.make ~schema:Error_body.t_openapi_schema
    ~error_body:(fun error -> Error_body.json (Error_policy.error_message error))
    ~request_error_body:(fun error ->
      Error_body.json (Error_policy.request_error_message error))
    ~request_error_status:(function
      | Request_error.Malformed_body _ -> Error_policy.unprocessable_entity
      | error -> Error_policy.status_of_request_error error)
    ()
```

`error_body` handles application errors, including validation failures.
`request_error_body` handles malformed bodies, oversized bodies, and unsupported
media types. Both must encode the shape described by `schema`; the constructor
does not validate arbitrary JSON against that schema.

The default body carries a machine-readable `code`; this custom `ExampleError` shape
does not. To let generated clients branch on the cause, add a `code` field to the
DTO (set it from `Error_policy.error_code` / `Error_policy.request_error_code`) and
document it as an enum, starting from `Error_policy.error_schema ~registry ()`,
whose `code` enumerates every framework and registered code.

The optional `request_error_status` is used for both HTTP responses and the
OpenAPI catalogue. Omit it to retain the framework defaults. This example
changes malformed JSON from 400 to 422. Match on error
constructors, not diagnostic text: catalogue generation uses representative
errors, so message-dependent status selection cannot be documented reliably.

Application-error statuses retain the framework defaults, and infrastructure
failures retain the framework's logging. The example uses a single message for
validation failures; choose a richer shared DTO if clients need field details.

## 4. Attach the pieces to an endpoint

```ocaml
let endpoint =
  Endpoint.post
    Route.(root / "items")
    (fun _actor name _params -> App_effect.return (1, name))
    ~auth:Authentication.public ~policy ~summary:"Create an item"
    ~operation_id:"exampleCreateItem" ~body:request_codec
    ~response:
      (Response.json ~status:`Created ~description:"Created item"
         response_codec)
```

The example handler stands in for a service returning an id and name. The
endpoint validates the body before calling it and encodes the returned tuple
through `Item.of_domain`. Pass the same policy to other endpoints that share
the error contract. A production composition root can pass the endpoint list
to `Server.run`; the example uses `Http_harness` to demonstrate responses.

## Existing DTOs and advanced policies

A DTO type can derive its codec from the same declaration that produces the encoder
and schema, so they cannot drift:

```ocaml
type entry = { ... }
[@@deriving to_yojson, openapi_schema, response_codec]

let entry_codec = Api_codec.Response.contramap entry_of entry_response
```

`request_codec` is the request counterpart and yields a function applied to the
validator: `create_request_codec ~validate:validate_create`. The lower-level
`Api_codec.Response.make` and `Api_codec.Request.make` remain available when a codec
is assembled by hand, for example when the encoder is not a derived `to_yojson`, or
the module-based `of_module` constructors when a DTO already exposes the required
names. The runnable example's [Dune file](../../orest-web/examples/dune) shows
its required libraries and PPX configuration.

`Error_policy.make` is the only way to build a policy. Every response is a body
function and a status function, so the documented catalogue is derived from what
the server sends. The one exception is `~error_responses`, which replaces the derived
application-error catalogue for a surface, such as the health probes, that documents
its few answers in its own words; keeping that list aligned with its `~error_status`
is the caller's responsibility.

See also the [DTO convention](dto-convention.md),
[structured error model](structured-error-model.md), and
[framework reference](../../orest-web/README.md).

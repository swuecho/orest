# DTO convention

DTO modules define the public JSON boundary of the API. They are the single
source of truth for request decoding, response encoding, validation entry
points, and OpenAPI schemas. They must not depend on Dream, `Endpoint`, a
repository, or a service.

## Module responsibilities

Each feature follows this split:

```text
Account_dto             JSON types, codecs, schemas, validation conversion
Registry_dto            JSON types, codecs, schemas, validation conversion
Account_controller      routes and service orchestration
Registry_controller     routes, endpoint descriptors, and service orchestration
```

The dependency direction is:

```text
Controller → Endpoint descriptor → DTO → Application command/domain
```

Executable endpoints pair a framework-neutral `Api_contract.operation` with a
Dream handler. `Openapi_document` consumes only those neutral contracts; it is
a standalone runtime library and does not depend on `Endpoint`, Dream, or the
web library. The schema PPX remains compile-time-only and does not render API
documents.

DTO request types are abstract in `.mli` files. Callers decode and validate
them through exported functions instead of accessing their wire fields.

## Request flow

```text
HTTP request
  → bounded JSON body read
  → strict `of_yojson` decoder
  → DTO request value
  → DTO validation/conversion function
  → application command
  → service use case
```

For example, the account registration endpoint combines the DTO-owned parts:

```ocaml
let registration_codec =
  Api_codec.Request.make ~schema:registration_request_openapi_schema
    ~decode:registration_request_of_yojson ~validate:validate_registration
```

The codec is built in the DTO module. The DTO owns the request type, its decoder
and schema, its input validation, and the conversion to
`Account_input.registration`. A dedicated application command type is used only
when it adds meaning beyond an existing domain input type.

All request record decoders use strict mode:

```ocaml
[@@deriving of_yojson { strict = true }, openapi_schema]
```

This rejects unknown fields and agrees with the generated
`additionalProperties: false` schema.

## Response flow

```text
domain value
  → DTO `of_domain` conversion
  → typed response DTO
  → generated `to_yojson` encoder
  → HTTP JSON response
```

Response JSON must be produced from typed records rather than assembled with
raw `Yojson.Safe.t` values. A single-key envelope such as `{"article": ...}` is
expressed by wrapping the resource codec, which also registers the envelope
component:

```ocaml
let article_codec =
  Api_codec.Response.make ~schema:article_openapi_schema
    ~encode:article_to_yojson
  |> Api_codec.Response.contramap of_view

let response_codec =
  Api_codec.Response.wrap ~key:"article" ~component:"ArticleResponse" article_codec
```

Envelopes with several keys, such as the article list with its count, remain
derived records.

The dynamic-key error response is the sole exception. It has a typed OCaml
representation and a custom encoder because its inner object cannot be modeled
as a fixed record.

## Naming

OCaml fields use `snake_case`. When the API requires another spelling, use a
JSON key attribute:

```ocaml
type article =
  { tag_list : string list [@key "tagList"];
    created_at : Timestamp.t [@key "createdAt"];
    favorites_count : int64
      [@key "favoritesCount"] [@openapi.format "int64"] }
```

`Timestamp.t` from `dto_support` holds a `Ptime.t`, encodes as RFC 3339, and
documents the `date-time` format itself.

The OpenAPI PPX reads the same `[@key]` attribute, so codecs and documentation
use identical field names. Do not introduce camelCase OCaml labels or duplicate
the JSON spelling in a handwritten schema.

Use these suffixes consistently:

- `_request` for incoming envelope types.
- `response` for a single-resource envelope and `list_response` for a collection.
- `validate_*` for DTO-to-command validation and conversion.
- `of_domain` or a specific `*_of_domain` name for domain-to-DTO conversion.
- `*_body` for endpoint descriptors outside the DTO module.

## OpenAPI components

Reusable records declare a stable, globally unique component name:

```ocaml
type profile = { ... }
[@@deriving to_yojson, openapi_schema]
[@@openapi.component "Profile"]
```

`Openapi_document` extracts named schemas into `components.schemas` and
replaces their occurrences with `$ref` values. Component names describe the
wire concept, use PascalCase, and must not depend on an OCaml module path.
Conflicting definitions with the same name are rejected while generating the
document.

Use `[@openapi.required]` when an option is always present in JSON but may have
a `null` value. Use `[@openapi.format "..."]` for formats such as `int64`.

A PATCH-style field that must distinguish absent from `null` from a value is
declared as `Json_field.String.t` (or another `'a Json_field.t`) with
`[@default Json_field.Absent]`; a derived `option` cannot tell the first two
apart.

## Adding a DTO

1. Define request and response wire records in the feature DTO module.
2. Derive strict request decoders, response encoders, and schemas.
3. Add `[@key]`, `[@openapi.required]`, formats, and component names as needed.
4. Convert requests to application commands with `validate_*`.
5. Convert domain values to typed response DTOs before encoding.
6. Keep request types abstract in the DTO interface.
7. Assemble body descriptors in the feature endpoint module.
8. Register routes and call services in the controller.
9. Add compatibility tests for JSON keys, nulls, envelopes, and schemas.

For module-based codecs and a complete runnable endpoint, see
[JSON error policies and codec helpers](error-policies-and-codecs.md).

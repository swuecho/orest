# DTO convention

DTO modules define the public JSON boundary of the API. They are the single
source of truth for request decoding, response encoding, validation entry
points, and OpenAPI schemas. They must not depend on an HTTP server, `Endpoint`, a
repository, or a service.

## Module responsibilities

Once an application has more than one feature, each feature follows this split
(the module names are illustrations; the [starter](../../starter/src/notes.ml) keeps
its wire types and endpoints in one module):

```text
Account_dto             JSON types, codecs, schemas, validation conversion
Account_controller      routes, endpoint descriptors, and service orchestration
Note_dto                JSON types, codecs, schemas, validation conversion
Note_controller         routes, endpoint descriptors, and service orchestration
```

The dependency direction is:

```text
Controller → Endpoint descriptor → DTO → Application command/domain
```

Executable endpoints pair a framework-neutral `Api_contract.operation` with an
`Http.handler`. `Openapi_document` consumes only those neutral contracts; it is
a standalone runtime library and does not depend on `Endpoint`, an HTTP server, or the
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

For example, the account registration endpoint derives its codec from the type:

```ocaml
type registration_request = { user : new_user }
[@@deriving request_codec]

let registration_codec =
  registration_request_codec |> Api_codec.Request.and_then validate_registration
```

`request_codec` on its own also derives the `to_yojson` encoder, the strict
`of_yojson { strict = true }` decoder, and `openapi_schema`; `response_codec` on its own
derives `yojson` and `openapi_schema`. Name one of those derivers yourself only to
change it, as an explicit entry replaces the one that would be added.
`make new-dto name=Widget` prints a response and request pair in this form, and
[request and response codecs, step by step](codec-derivers-tutorial.md) walks through
every attribute.

The `request_codec` derivation emits `registration_request_codec`, a ready codec, and
`Api_codec.Request.and_then` adds the DTO-owned validator after its own checks. Because the decoder and the schema are generated
from the same type declaration, they cannot drift. The DTO owns the request type, its
decoder and schema, its input validation, and the conversion to
`Account_input.registration`. A dedicated application command type is used only
when it adds meaning beyond an existing domain input type.

All request record decoders use strict mode:

```ocaml
[@@deriving request_codec]
```

This rejects unknown fields and agrees with the generated
`additionalProperties: false` schema.

When a request field becomes a domain type, write the record the handler receives
and mark each field with `[@parse Team_slug.parse]` or `[@validate validate_name]`.
`request_codec` then generates the string-typed wire record, so there is no separate
wire type or field-by-field conversion function to keep in step with it. See
[Parse fields into domain types](derived-boundaries.md#parse-fields-into-domain-types).

## Response flow

```text
domain value
  → DTO `of_domain` conversion
  → typed response DTO
  → generated `to_yojson` encoder
  → HTTP JSON response
```

Response JSON must be produced from typed records rather than assembled with
raw `Yojson.Safe.t` values. The `response_codec` derivation pairs the encoder and
schema in a single value:

```ocaml
type entry = { ... }
[@@deriving response_codec]

let entry_codec = Api_codec.Response.contramap entry_of entry_response
```

A single-key envelope such as `{"user": ...}` is expressed by wrapping the
resource codec, which also registers the envelope component:

```ocaml
let response_codec =
  Api_codec.Response.wrap ~key:"user" ~component:"UserResponse" user_codec
```

Envelopes with several keys, such as the entry list with its count, remain
derived records.

The dynamic-key error response is the sole exception. It has a typed OCaml
representation and a custom encoder because its inner object cannot be modeled
as a fixed record.

## Naming

OCaml fields use `snake_case`. When the API requires another spelling, use a
JSON key attribute:

```ocaml
type entry =
  { tag_list : string list [@key "tagList"];
    created_at : Timestamp.t [@key "createdAt"];
    created_by : Id.t [@key "createdBy"] }
[@@deriving response_codec]
```

`Timestamp.t` (in `Orest_domain`) holds a `Ptime.t`, encodes as RFC 3339, and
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
[@@deriving response_codec]
[@@openapi.component "Profile"]
```

`Openapi_document` extracts named schemas into `components.schemas` and
replaces their occurrences with `$ref` values. Component names describe the
wire concept, use PascalCase, and must not depend on an OCaml module path.
Conflicting definitions with the same name are rejected while generating the
document.

Use `[@openapi.required]` when an option is always present in JSON but may have
a `null` value. Declare database identifiers as `Id.t` (a string on the wire; see
[generated TypeScript client](typescript-client.md)) and use `[@openapi.format "..."]`
for other formats.

An identifier field also carries `[@openapi.brand "<Kind>Id"]`, which names the
scalar as a shared component and flags it as an identifier kind. The generated
TypeScript client gets a named alias per kind; the hand-written data layer in
`ui/src/api/ids.ts` turns those aliases into nominal types, so a `ProjectId`
cannot be passed where a `UserId` is expected. The brand descends through an
`option` and a `list`, so apply it to the field:

```ocaml
{ id : Id.t [@openapi.brand "CommentId"];
  parent_id : Id.t option [@key "parentId"] [@openapi.brand "CommentId"];
  owners : Id.t list [@openapi.brand "UserId"] }
```

A PATCH-style field that must distinguish absent from `null` from a value is
declared as `Json_field.String.t` (or another `'a Json_field.t`) with
`[@default Json_field.Absent]`; a derived `option` cannot tell the first two
apart.

## The domain type as the wire type

When a response is a faithful projection of a domain record — same fields, same
meaning — it does not need a DTO. Give each domain value type its wire codec and
derive the contract on the record itself:

```ocaml
(* an application's domain/team.ml *)
type t = {
  id : Team_id.t;
  slug : Team_slug.t;
  name : string;
  is_personal : bool; [@key "isPersonal"]
  created_by : User_id.t; [@key "createdBy"]
  created_at : Timestamp.t; [@key "createdAt"]
}
[@@deriving yojson, openapi_schema] [@@openapi.component "Team"]

let openapi_schema = t_openapi_schema
```

The identifier and value modules own their wire form, each with one `include`:
`Wire.Int_id` for an opaque `int64` id, `Wire.String_value` for a validated string,
and `Wire.String_enum` for a closed set. `Team_id` therefore exposes
`to_yojson`/`of_yojson`/`t_openapi_schema` that read and emit a string and declare the
branded `TeamId` component, so `[@openapi.brand]` is not repeated on the field;
`Team_slug` emits a plain string; `Timestamp` emits a `date-time` string. The web
layer then has no `team` DTO and no `team_of` converter:

```ocaml
let team_codec =
  Api_codec.Response.make ~encode:Team.to_yojson ~decode:Team.of_yojson
    ~schema:Team.openapi_schema
```

Two costs come with this shape. Wire annotations (`[@key]`,
`[@openapi.component]`) live on the domain record, and every layer that
constructs the record depends on `orest_domain` for `Timestamp.t`. Use it for 1:1
shapes; keep an explicit DTO for projections, envelopes, and aggregates
(`entry_detail`, `me`, `save_response`) whose wire shape differs from the domain.
`Team`, `Project`, `UserSummary`, and `RegistryEntry` are declared this way;
`TeamMember`, `ProjectMember`, `ProjectTag`, `RegistryEntryDetail`, and `Me` keep
explicit DTOs because their wire shape is a projection or an aggregate.

## Adding a DTO

1. Define request and response wire records in the feature DTO module.
2. Derive strict request decoders, response encoders, and schemas, plus the matching
   `request_codec`/`response_codec`.
3. Add `[@key]`, `[@openapi.required]`, formats, and component names as needed.
4. Use `<name>_codec` as the body codec. When a request converts to an application
   command, write `validate_*` and use `<name>_codec |> Api_codec.Request.and_then
   validate_*`.
5. Convert domain values to typed response DTOs before encoding, then
   `Api_codec.Response.contramap`. For a 1:1 response, skip the DTO entirely: see
   [The domain type as the wire type](#the-domain-type-as-the-wire-type).
6. Keep request types abstract in the DTO interface.
7. Assemble body descriptors in the feature endpoint module.
8. Register routes and call services in the controller.
9. Add compatibility tests for JSON keys, nulls, envelopes, and schemas.

For module-based codecs and a complete runnable endpoint, see
[JSON error policies and codec helpers](error-policies-and-codecs.md).

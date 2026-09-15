# Typed payloads in the generated OCaml client

This note scopes the work that turns the generated OCaml client from
"shape-typed" into "payload-typed" without inventing OCaml types from JSON
Schema. It records what shipped (typed responses and typed request bodies), and
why the deeper "type-indexed contract" foundation was investigated and dropped.

## Goal

One endpoint description should give a consumer a compile-time-checked call
*and* a compile-time-checked payload, while the payload type remains the
application's own DTO. The contract carries JSON Schemas, not OCaml types, and
inverting a schema into OCaml types would duplicate the DTO modules and be lossy
for `oneOf`, `anyOf`, and `$ref`. So the design must thread the application's
own codec through the generated call rather than synthesize a type.

## Constraints

- `Api_contract.operation` is type-erased and is shared by the server, the
  OpenAPI document, the mock, and the diff. It stays as it is; typing is added
  around it, not by changing it.
- The application's DTO modules (`of_yojson` / `to_yojson` / schema) remain the
  single source of the payload type.
- `api_client` stays free of application code and of any framework codec type,
  so it only needs a decode function, not a schema-aware codec.

## Shipped: typed responses (3a)

`Api_client.call_decode` runs a decoder on the success body:

```ocaml
val call_decode :
  ?path:(string * string) list ->
  ?query:(string * string) list ->
  ?headers:(string * string) list ->
  ?body:Yojson.Safe.t ->
  operation_id:string ->
  decode:(Yojson.Safe.t -> ('a, string) result) ->
  t ->
  ('a, error) result Lwt.t
```

A decode failure becomes an existing `Invalid_response`. `Api_client.json_decoder`
is the identity decoder, so a caller that wants raw JSON passes
`~decode:Api_client.json_decoder`.

The generator now emits `~decode` for every operation with a JSON success
response and calls `call_decode`:

```ocaml
let get_project_registry_entry ~project ~id ~decode ?(headers = []) client =
  Api_client.call_decode ~operation_id:"getProjectRegistryEntry"
    ~path:[ ("project", project); ("id", id) ]
    ~headers
    ~decode
    client
```

Because `~decode` is a function parameter, the generated function is
polymorphic and the result type is inferred from the decoder:

```ocaml
match Orest_api_client.get_project_registry_entry
        ~project ~id ~decode:Registry_entry.of_yojson client with
| Ok (entry : Registry_entry.t) -> ...
| Error error -> ...
```

This is the property that makes the increment worthwhile: the payload type is
the consumer's DTO, the generator still knows nothing about application types,
and a contract change that alters a required parameter is still a compile error.

## Shipped: typed request bodies (3b)

A request body is typed the same way as the response. The runtime still takes
`?body:Yojson.Safe.t`; the generated function takes the application's encoder and
the domain value, and encodes before calling:

```ocaml
let create_entry ~decode ?(headers = []) ~encode ~body client =
  Api_client.call_decode ~operation_id:"createEntry"
    ~headers ~decode ~body:(encode body) client
```

- `~encode : ('a -> Yojson.Safe.t)` is inferred from the call site
  (`~encode:Create_entry.to_yojson`), so `~body` is the application value.
- A caller that wants raw JSON passes `~encode:(fun json -> json)`.
- An optional body stays `?body`, encoded with `?body:(Option.map encode body)`.
  `~encode` remains required even with no body, because it is what fixes the
  payload type; passing `~encode` with `?body` omitted sends no body.
- This added a labelled argument to the generated facade. That is acceptable
  because the generated file is not committed and a consumer regenerates it.

Request-body *validation* is unchanged and stays on the server; the encoder only
produces the wire value. The fixture now covers a required typed body
(`create_note`) and an optional one (`patch_note`), and the generated-source test
asserts the `~encode` shape.

## Not pursued (3c): the codegen-free typed client

The last idea was an endpoint that carries its response codec, so that a
homogeneous endpoint list could yield typed calls with no generated file. A
prototype shows this cannot work in OCaml, and the reasons are structural rather
than incidental.

An endpoint list is homogeneous, so each endpoint's response type has to be
hidden behind an existential:

```ocaml
type 'a typed = { operation_id : string; decode : string -> ('a, string) result }
type packed = Pack : 'a typed -> packed
```

Unpacking cannot produce a typed value, because the type escapes its scope:

```text
Error: This expression has type ($a, string) result
       but an expression was expected of type 'a
       The type constructor $a would escape its scope
```

The only workaround is a rank-2 consumer, which must treat the decoded value as
opaque:

```ocaml
type consumer = { consume : 'a. ('a, string) result -> unit }
let with_result (Pack op) raw (c : consumer) = c.consume (op.decode raw)
```

So a codegen-free typed client would force every call site into a continuation
that cannot use the decoded payload — worse than the generated facade, which
knows each operation's decoder statically.

The other half, a single `Codec.t` owning encode and decode, does not compose:
`Response.contramap` adapts `'domain -> 'wire` for encoding, and there is no
matching `'wire -> 'domain` to adapt decoding. That is why `Api_codec` keeps
`Request` (decode + validate) and `Response` (encode) apart; merging them would
make `contramap` partial.

The capability itself is already met: a generated client plus
`Api_client.dream_transport` gives an in-process typed call, and generation is
offline and needs no database or server.

Decision: do not build 3c. Keep the generated client as the typed consumer path
and keep `Request`/`Response` separate.

## Sequencing

1. **3a — done.** `call_decode`, generator `~decode`, tests, docs.
2. **3b — done.** Generator `~encode` for request bodies (required and optional),
   fixture tests, docs.
3. **3c — investigated and dropped.** A codegen-free typed client is not
   expressible over a homogeneous endpoint list; the generated client is the
   typed path.

## Testing

`support/client_generator/test` already generates a client from a fixture at
build time and drives it in-process against the fixture handler. `3a` added a
test that decodes `{"id":"42"}` into a `string` through a hand-written decoder,
proving the return type follows the decoder. `3b` added `create_note` (required
body, encoded from `Note.t`) and `patch_note` (optional body, present and absent),
both decoded back.

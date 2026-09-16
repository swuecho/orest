# Type-indexed endpoint tutorial

For a direct design comparison and a pointer to the preserved pre-GADT implementation,
read [Endpoint implementation: without and with GADTs](endpoint-gadt-comparison.md).

If syntax such as `type _ endpoint_method` or `type a.` is unfamiliar, read
[Understanding OCaml GADT syntax](../learning/gadt-syntax-guide.md) first. It explains the
underscore slots, constructor result types, type refinement, and locally
abstract types independently of the HTTP design.

## Start here: you normally do not write a GADT

The endpoint module uses generalized algebraic data types (GADTs) internally,
but controllers should normally use the grouped public builders:

```ocaml
Endpoint.get
Endpoint.post
Endpoint.post_result
Endpoint.put
Endpoint.patch
Endpoint.delete
```

There is one builder per method and request-body shape; the success representation is
not part of the choice. Every builder takes a required `~response`, built by
`Response.json` for a JSON body or `Response.no_content` for an empty `204`.

These builders create the GADT values for you. To add an endpoint, choose a
builder from the route's method, body, authentication, and response shape. You
only need to understand the GADT section when changing `Endpoint` itself or
when a compiler error exposes one of its type indices.

## A complete authenticated POST example

An endpoint has three route-specific pieces: a body descriptor, a response
descriptor, and an operation.

First describe how JSON becomes a validated application input:

```ocaml
(* create_request declares
   [@@deriving of_yojson { strict = true }, openapi_schema, request_codec], which
   emits [create_request_codec]. *)
let create_codec = create_request_codec ~validate:validate_create
```

The two types in `('raw, 'validated) Endpoint.json_body` are intentionally
different:

- `'raw` is the record decoded directly from untrusted JSON;
- `'validated` is the value passed to the operation after validation.

Next describe the successful response:

```ocaml
let comment_response =
  Response.json
    ~status:`Created
    ~description:"Created comment"
    Registry_dto.comment_codec
```

The encoder and schema live in the same descriptor, so runtime JSON and the
OpenAPI contract are selected together. JSON responses accept any body-capable
status (`OK`, `Created`, `Accepted`, `Non_Authoritative_Information`,
`Partial_Content`); pass `~response:(Response.no_content ())` for a 204, on any
method. A response
may declare headers with `~headers`: `Response.header` for a fixed value,
or `Response.header` for a value computed from the handler's
output, such as a `Location` on creation.

The operation receives authentication evidence and the validated body:

```ocaml
let create project context =
  let actor = user_id (Handler_context.auth context) in
  let command = Handler_context.body context in
  service.create_comment ~actor ~project_id:project command
```

The leading `project` argument comes from the route. Finally assemble the endpoint:

```ocaml
Endpoint.post
  Route.(root / "api" / "projects" /: project_id / "comments")
  create
  ~auth:auth.required
  ~body:create_body
  ~response:comment_response
  ~summary:"Create a comment"
  ~operation_id:"createEntryComment"
```

The builder guarantees the processing order:

```text
authenticate -> decode path/query -> decode JSON -> validate -> run operation
-> encode response
```

It also derives the request schema, success response, JSON request errors, and
OpenAPI security declaration from the same typed values used at runtime.

## Choosing a builder

| Route shape | Builder |
| --- | --- |
| GET | `Endpoint.get` |
| POST without a request body | `Endpoint.post_result` |
| POST with a JSON body | `Endpoint.post` |
| PUT with a JSON body | `Endpoint.put` |
| PATCH with a JSON body | `Endpoint.patch` |
| DELETE | `Endpoint.delete` |
| POST/PUT/PATCH with an optional JSON body | `Endpoint.post_optional` / `put_optional` / `patch_optional` |

Every builder takes the success response as `~response`: `Response.json` returns a body
at its codec's status, and `Response.no_content ()` returns an empty `204`. A `204`
endpoint therefore uses the same builder as any other and only changes the response
value.

Every typed builder takes an authentication policy. The policy controls the precise
handler context:

```ocaml
Authentication.public
(* handler receives unit *)

auth.optional
(* auth : Account.t Authentication.scheme; handler receives
   Account.t Authentication.authenticated option *)

auth.required
(* handler receives Account.t Authentication.authenticated *)
```

## Typed routes

Every builder takes a `Route.t` instead of a path string. A route is written left to
right from `Route.root`, and its type records the path parameters as leading curried
arguments of the handler:

```ocaml
let id = Route.param ~name:"id" Request_decoder.Codec.int64

Route.(root / "items")        (* handler: context -> ...        *)
Route.(root / "items" /: id)  (* handler: id -> context -> ...  *)
```

The Dream pattern (`/items/:id`), the OpenAPI path parameters, and the decoder that
parses and applies the parameters all come from that one value, so they cannot
disagree. A literal segment that is empty, contains `/`, or starts with `:` is rejected
when the route is built. Invalid parameters are reported together as
`App_error.Invalid_input`, labelled with their names, alongside any query or header
errors from the request decoder.

Every builder also takes a request decoder for query and header inputs, supplies its
decoded value to the handler as `Handler_context.params`, and derives its OpenAPI
parameter metadata. Omit `~request` when there are no query or header parameters.

`Request_decoder` provides typed extractors for the common HTTP parameter shapes:

| Input | Decoder |
| --- | --- |
| Required query parameter | `required_query` |
| Optional query parameter | `optional_query` |
| Repeated query parameter | `repeated_query` |
| Required header | `required_header` |
| Optional header | `optional_header` |

Each extractor accepts a scalar parser such as `string`, `nonempty_string`, `int`,
`int32`, `int64`, `float`, `bool`, `uuid`, `date`, `date_time`, or `enumeration`.
Parsing failures become `App_error.Invalid_input` values labeled with the parameter or
header name. `repeated_query` parses every occurrence and emits an array schema in
OpenAPI. `Codec.or_else` accepts either of two wire forms of the same value, and
`Request_decoder.default` supplies a value for an optional parameter without repeating
`Option.value` at the use site.

Decoders compose applicatively:

```ocaml
let list_request =
  let open Request_decoder.Syntax in
  let+ limit = Request_decoder.required_query ~name:"limit" Request_decoder.Codec.int32
  and+ tags =
    Request_decoder.repeated_query ~name:"tag" Request_decoder.Codec.nonempty_string
  in
  (limit, tags)
```

Use `Request_decoder.Codec.refine` to build an opaque domain type from a primitive codec,
`Request_decoder.map` for pure conversion of the combined value, and
`Request_decoder.validate` when a conversion can fail with one or more
`Validation.error` values (`Validation.parsed ~field` lifts a single-field parser).

## The public boundary

`Endpoint.t`, JSON body descriptors, JSON response descriptors, and the indexed
constructors are hidden by `endpoint.mli`. Normal controllers cannot construct
inconsistent records directly. There is no untyped escape hatch: every endpoint,
including the health probes, goes through the typed builders.

The grouped builders are the only public route-building vocabulary. The grouping
communicates the successful response shape without exposing the GADT or maintaining
a second set of legacy aliases.

## Reading handler types

The public interface gives common handler shapes descriptive names. For example:

```ocaml
type ('context, 'request, 'output) handler =
  'context -> 'request -> Dream.request -> 'output result_lwt

type ('context, 'request, 'input, 'output) body_handler =
  'context ->
  'request ->
  'input ->
  Dream.request ->
  'output result_lwt
```

Read the type arguments in processing order. An
`('auth, 'params, 'body, 'response) body_handler`
receives authentication context, decoded path/query parameters, validated JSON body,
and the original Dream request, then asynchronously returns the response value or an
`App_error.t`.

The shorter aliases do not wrap functions or add runtime work. They only make
`endpoint.mli` and compiler messages easier to scan.

## What the three type indices mean

Internally, an endpoint specification has three indices:

```ocaml
type ('body, 'context, 'output) specification
```

Read them from left to right:

1. `'body` says whether the route has a JSON request body;
2. `'context` is the value produced by authentication;
3. `'output` is the successful application result.

Whether success is JSON or an empty 204 is not a specification index: it is the
`success` value, whose two private constructors `Json` and `No_content` fix `'output`
when the compiler matches them.

The typed path/query value is deliberately not a specification index. Its type is
existential inside the operation constructor: the decoder may choose any request type,
provided the handler accepts that exact same type.

The indices are compile-time labels. Values such as `no_body` and `has_body` do not add
data to each request.

## Step 1: the method constrains the body

The method witness is a GADT:

```ocaml
type _ endpoint_method =
  | Get_method : no_body endpoint_method
  | Post_method : 'body endpoint_method
  | Put_method : 'body endpoint_method
  | Patch_method : has_body endpoint_method
  | Delete_method : no_body endpoint_method
```

The result after `:` is the important part. `Get_method` produces only a
`no_body endpoint_method`; `Patch_method` produces only a
`has_body endpoint_method`.

The specification uses the same `'body` variable for its method and operation:

```ocaml
type ('body, 'context, 'output) specification = {
  meth : 'body endpoint_method;
  operation : ('body, 'context, 'output) operation;
  (* ... *)
}
```

Consequently, a GET method cannot be combined with `With_body`. Their body
indices would have to be both `no_body` and `has_body`, which is impossible.

POST and PUT deliberately accept either index because this project has routes
with and without bodies. PATCH is restricted to a body, while GET and DELETE
are restricted to no body.

## Step 2: authentication constrains the handler context

Authentication is indexed by the value delivered to the operation:

```ocaml
type _ authentication =
  | Policy : 'context Authentication.policy -> 'context authentication
```

The policy preserves its context type. A public policy makes the operation receive
`unit`; a required policy forces the operation to accept an
`authenticated` value; an optional policy forces it to accept
`authenticated option`.

This is why authentication behavior and OpenAPI security cannot drift apart
on a typed route: both are extracted from the same policy.

## Step 3: the operation constrains body and response

The operation GADT describes the legal handler shapes:

```ocaml
type (_, _, _) operation =
  | Without_body :
      'request Request_decoder.t
      * ('context -> 'request -> Dream.request ->
         ('output, App_error.t) result Lwt.t)
      -> (no_body, 'context, 'output) operation

  | With_body :
      'request Request_decoder.t
      * ('raw, 'input) json_body
      * ('context -> 'request -> 'input -> Dream.request ->
         ('output, App_error.t) result Lwt.t)
      -> (has_body, 'context, 'output) operation
```

Notice how each constructor has a different handler function:

- every constructor carries the decoder for typed path/query inputs;
- `Without_body` receives context, decoded input, and the Dream request;
- `With_body` additionally receives the validated JSON body.

The operation does not fix the success representation; the `success` value in the
specification does, so a `204` and a JSON body use the same operation constructor.

## Step 4: the success value constrains the encoder

The success response is a private value that connects an application output to its
HTTP form:

```ocaml
type 'output success = private
  | Json : 'output json_response -> 'output success
  | No_content : unit header list -> unit success
```

If the operation returns a registry comment, `Json` must contain the matching
`Registry_dto.comment_codec` response codec. An encoder for another type will not fit.
`No_content` fixes the output to `unit` and always represents a successful 204 result,
so a bodyless success cannot accidentally return a JSON value. The constructors are
private: `Response.json` and `Response.no_content` are the only ways to build one.

## How the compiler opens the GADT

The private endpoint compiler pattern matches on the operation, and renders the
success value through one shared function:

```ocaml
match specification.operation with
| Without_body (decoder, operation) -> ...
| With_body (decoder, body, operation) -> ...
```

There is no fallback branch. The GADT indices prove that these are all legal
combinations. Inside each branch, OCaml learns more precise types. In the
`With_body` branch it knows there is a request decoder and a body descriptor and may
safely decode them in order. The success value is matched once by `respond` and
`document`:

```ocaml
match success with
| Response.Json response -> encode response value
| Response.No_content headers -> Dream.empty ~headers `No_Content
```

The locally abstract type declaration:

```ocaml
type body context output.
```

tells OCaml to keep all three indices distinct until pattern matching refines
them. This syntax is commonly needed in functions that consume GADTs.

## Reading common compiler errors

### `has_body` is not compatible with `no_body`

The chosen method and operation disagree about whether a body exists. Check
that a GET or DELETE uses a bodyless builder and that PATCH uses `patch`.

### `authenticated option` was expected

The route uses `auth.optional`, but its operation is written as if a
user is always present. Handle `None`, or change the policy to `required` if
the API contract requires a user.

### The response encoder accepts the wrong type

The operation's successful result and `Response.json` encoder must
have the same type. Convert the domain value to its response DTO before
returning it, or use the matching DTO encoder.

### `unit` was expected for a no-content endpoint

`Endpoint.delete` with `~response:(Response.no_content ())` returns
`(unit, App_error.t) result Lwt.t`. Use `Response.json` if the endpoint should return a
resource representation instead.

## When extending `Endpoint`

Prefer extending the small grouped API inside `Endpoint` rather than duplicating the
authentication/decode/validate/encode pipeline. A new builder should construct one
legal private specification and leave execution to the compiler.

Only add a new GADT index or constructor when it rules out a meaningful invalid
combination. Type-level distinctions have a learning cost; they should enforce
a real HTTP invariant rather than merely restating a naming convention.

After changing the endpoint compiler:

```sh
ocamlformat --inplace orest-web/endpoint.ml
dune build
dune runtest
```

## Related documentation

- [Endpoint combinator pattern](endpoint-combinator-pattern.md)
- [Typed authentication contexts](typed-authentication-contexts.md)
- [Typed sqlc query cardinality](typed-query-cardinality.md)
- [DTO convention](dto-convention.md)

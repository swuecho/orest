# orest_web

A small, typed HTTP framework over [Dream](https://aantron.github.io/dream/)
for JSON APIs. The core `orest-web` library owns the typed-endpoint DSL:
typed routes and parameters, request decoding, authentication policies,
endpoint compilation with an exception boundary, a shared error policy with a
derived OpenAPI catalogue, and the success/error response values. Serving lives
in the separate `orest-web.runtime` library: the standard middleware stack, the
listening socket, drained shutdown, CORS, security headers, rate limiting,
access logging, telemetry, and health probes. An application that only builds
endpoints does not depend on the runtime.

Both libraries are wrapped: core modules live under `Orest_web`, runtime modules
under `Orest_web_runtime`. Applications typically add `-open Orest_web` (and,
where they serve, `-open Orest_web_runtime`) to the dune flags of the libraries
that build endpoints. `Orest_web` also re-exports `App_effect`, `App_error`,
`Validation`, and `Json_field`, so that one open covers everything a handler or DTO
names; they live in the wrapped `orest-web.app_kernel`, `orest-web.validation_support`,
and `orest-web.dto_support` libraries, which a layer that must not depend on the
framework opens directly (`-open App_kernel`).

## What an API writes

Every OCaml block on this page is compiled by `make check`, as one module that builds
from the first block to the last, so the examples cannot drift from the API.

To start a new API, copy the [starter](examples/starter/README.md): a small notes
service with a library, a server entry point, and an in-process test, built and tested
by `make check`. For a complete example with validation, authentication, and HTTP
assertions, follow the
[executable endpoint tutorial](../docs/product/type-indexed-endpoint-tutorial.md).
Its OCaml blocks are compiled and run by `make docs-examples` and `make check`.

A feature module builds a list of endpoints from typed pieces:

```ocaml
open Orest_web
open Orest_web_runtime

(* The domain value and the service that owns it, which a real application defines in
   its own layers. *)
module Item = struct
  type t = { id : int64; name : string }
end

type item_service = { get : int64 -> Item.t App_effect.t }

(* The wire type. [response_codec] emits [item_response], its typed codec. *)
type item = { id : string; name : string }
[@@deriving to_yojson, openapi_schema, response_codec]

let item_of_item (item : Item.t) = { id = Int64.to_string item.id; name = item.name }
let item_codec = Api_codec.Response.contramap item_of_item item_response
let id = Route.param ~name:"id" Request_decoder.Codec.id

let endpoints ~(service : item_service) =
  [
    Endpoint.get
      Route.(root / "items" /: id)
      (fun id () -> service.get id)
      ~auth:Authentication.public ~operation_id:"getItem"
      ~response:(Response.json item_codec);
  ]
```

A handler receives the route's arguments first (its path parameters, and any query
or header inputs joined with `/?`), then the authentication context (`()` for a
public endpoint), then the body for `post`/`put`/`patch`.

The composition root hands the endpoints to `Server`:

```ocaml
let serve ~service =
  Server.run ~title:"Items API" Server_settings.default (endpoints ~service)
```

`Server.run` builds the standard stack, listens on the configured interface
and port, and drains in-flight requests on `SIGINT` or `SIGTERM`. Tests use
`Server.handler` with the same arguments and drive it in-process through
`Orest_web_testing.Http_harness`.

## Endpoint groups

Share a literal route prefix, tags, and an error policy across a feature:

```ocaml
let items =
  Group.make ~prefix:[ "api"; "items" ] ~tags:[ "Items" ] ()
```

Pass `~group:items` to any endpoint builder and use a relative route:
`Route.root` becomes `/api/items`, and `Route.(root /: id)` becomes
`/api/items/:id`. Authentication remains explicit on each endpoint. Endpoint
`~tags` and `~policy` override group defaults; tags replace rather than append,
and `~tags:[]` clears them.

See the [usage guide](../docs/product/endpoint-groups.md) and the migrated
[registry controller](../lib/web/registry/registry_controller.ml).

A group prefix is literal segments. When the shared prefix carries a path
parameter, compose the routes with `Route.scope` instead, so the parameter is
declared once and becomes each handler's leading argument:

```ocaml
let project_id = Route.param ~name:"project" Request_decoder.Codec.id
let entry_id = Route.param ~name:"entry" Request_decoder.Codec.id
let project route = Route.scope Route.(root /: project_id) route

(* Pattern /:project/entries/:entry: the prefix's parameter comes first. *)
let get_entry =
  Endpoint.get
    (project Route.(root / "entries" /: entry_id))
    (fun project entry () ->
      App_effect.return (Printf.sprintf "entry %Ld of project %Ld" entry project))
    ~auth:Authentication.public ~operation_id:"getEntry"
    ~response:(Response.json Api_codec.Response.string)
```

`Route.scope` rejects a parameter declared on both sides, and the
[workspace controller](../lib/web/workspace/workspace_controller.ml) uses one scope per
resource.

## Controller binding

A controller fixes its authentication policy and optional group once, so each
endpoint does not repeat `~auth` and `~group`:

```ocaml
(* A real service verifies the token and loads the user in this function. *)
let scheme =
  Authentication.bearer (fun token ->
      if String.equal token "secret" then App_effect.return "ada"
      else App_effect.fail App_error.Invalid_credentials)

let item_endpoints ~(service : item_service) =
  let module Api = Endpoint.Controller.Make (struct
    type context = string Authentication.authenticated

    let auth = scheme.required
    let group = Some items
  end) in
  [
    Api.get
      Route.(root /: id)
      (fun id _user -> service.get id)
      ~operation_id:"getItem" ~response:(Response.json item_codec);
  ]
```

`Api` exposes `get`, `post`, `put`, `patch`, and `delete`, matching the top-level
`Endpoint` builders minus `~auth` and `~group`. Every builder takes a required
`~response`, built by `Response.json` for a JSON body or `Response.no_content` for an
empty `204`.

## Modules

The core modules are under `Orest_web`; the serving modules (`Server`,
`Server_settings`, `Cors`, `Security_headers`, `Rate_limit`, `Request_log`,
`Request_telemetry`, `Request_trace`, `Request_deadline`, `Router`, `Signals`,
`Server_shutdown`, `Health`, `Api_docs`, `Contract_mock`) are under
`Orest_web_runtime`.

| Module | Owns |
| --- | --- |
| `Route` | Typed route patterns. `Route.(root / "items" /: id)` has a type that lists its path parameters as leading handler arguments; the Dream pattern, the OpenAPI parameters, and the decoder come from that one value. `Route.scope` prepends a shared parameterized prefix. Rejects malformed segments and repeated parameter names, within a route and across `scope`. |
| `Scalar_codec` | The scalar wire codecs shared by path parameters and query/header inputs: `string`, `nonempty_string`, `int`, `int32`, `int64`, `id`, `float`, `bool`, `uuid`, `date`, `date_time`, `enumeration`, `or_else`, and `refine`/`map` for opaque domain types. |
| `Request_decoder` | Query and header inputs built from `Scalar_codec` (re-exported as `Request_decoder.Codec`). Decoders compose applicatively: independent decoders combined with `and+` are all evaluated and their errors reported together, and `default` supplies a value for an optional parameter. A decoder joins a route with `Route.( /? )`, so its value is one more handler argument after the path parameters, and an endpoint without inputs has no argument for them. |
| `Api_codec` | Request codecs (decode plus validate plus schema) and response codecs (encode plus schema), with `Response.list` and `Response.wrap` for arrays and single-key envelopes. |
| `Authentication` | `public`, `optional`, and `required` policies for an `Authorization` scheme. A policy's type is the context the handler receives; its security is derived into the contract and the OpenAPI security scheme. `Authentication.scheme` bundles the two authenticating policies for one scheme; `Authentication.bearer` does the same for the standard HTTP bearer form, which generated clients format themselves. A policy may accept several wire schemes (`~accept`) while documenting one. |
| `Response` | Success responses (`json`, carrying codec, status, description, and headers in one value; `no_content`, an empty `204`), response `header`, and the metadata-only `documented` response used in catalogues. Every endpoint builder takes a required `~response`, so a `204` and a JSON body are chosen the same way. |
| `Policy` | How errors are documented and rendered: the single `make` constructor, the catalogues, and the responder. |
| `Group` | A shared route prefix, tags, and error policy for a group of endpoints. |
| `Endpoint_compiler` | The indexed specification type (GADT) whose constructors make illegal method/body/response combinations unrepresentable, and the single `compile` pass into a Dream handler plus `Api_contract.operation`. |
| `Endpoint` | The public surface: builds method, authentication, route, request decoder, body codec, response, error policy, and operation metadata into an `Endpoint.t`. One builder per method (`get`, `post`, `put`, `patch`, `delete`); the `~body` codec of `post`/`put`/`patch` decides whether the request must carry a body; the success representation comes from the required `~response`, so `Response.no_content ()` makes any of them a body-less `204`. Responses may declare headers and any body-capable status, and every builder accepts `~description` and `~deprecated`. |
| `Error_policy` | The HTTP status of every application and request error, the catalogue derived from the same cases, an immutable value-based registry for application-defined errors, and the default error rendering and logging. |
| `Request_id` | `X-Request-Id` correlation. |
| `Request_trace` | The trace and span id of the current request, set by the telemetry middleware; `current` exposes it to code and the `X-Trace-Id` header returns it. |
| `Request_log` | The access log: one aligned line per request with time, status (colored on a terminal), duration, request id, trace id, method, and target last (its length varies). |
| `Request_body` | The JSON body limit middleware and bounded body decoding. |
| `Cors` | The cross-origin policy and middleware. |
| `Security_headers` | Response security headers (HSTS, `nosniff`, referrer policy, frame options, CSP); applied by `Server.handler` and configurable through `Server_settings`. |
| `Rate_limit` | An in-memory fixed-window limiter; `middleware` answers `429` with a `Retry-After` header. |
| `Server_settings` | Plain server settings with `default` and `make`; the environment-backed specification lives in the optional `orest_web_env` library. |
| `Router` | JSON `404`, `405`, and `HEAD` fallbacks, including the `Allow` header. |
| `Server` | `cors`, `handler` (the standard stack: correlation, logging, CORS, body limit, typed endpoints, optional docs, extra routes, and a top-level exception boundary), `serve`, and `run`. `handler`/`run` take `~policy` so the endpoint error policy also renders `404`, `405`, and middleware failures; `~routes` mounts extra Dream routes before the fallbacks, and `~docs:false` leaves `/openapi.json` and `/docs` unmounted. |
| `Signals` | SIGINT/SIGTERM handling for drained shutdown. |
| `Server_shutdown` | Tracks in-flight requests so shutdown can wait for them. |
| `Request_deadline` | The per-request deadline watchdog: runs the handler with `App_effect.run_with_deadline` and cancels and renders a timeout when the budget is spent. |
| `App_telemetry` / `Request_telemetry` | One `Server` span per request, named by the matched operation id and reported with `http.route` (the route template, not the concrete path), `request.id`, and the response status; the ambient `App_telemetry.t` is what database and client calls record against. |
| `Contract_mock` | A Dream handler generated from an `Api_contract.operation` list, answering each operation with an example of its documented success response. |
| `Health` | `GET /health/live` and `GET /health/ready` over a readiness check. |
| `Api_docs` | `GET /openapi.json` and `GET /docs`, rendering the contract with the configured `title`, `version`, and `servers`. |
| `Request_error` | Malformed body, payload too large, unsupported media type. |

## Guarantees

- **One source for route, parameters, and documentation.** A path parameter is
  declared once in the `Route.t` and cannot disagree with the pattern or the
  OpenAPI document.
- **Authentication runs first**, then path and query decoding, then the body,
  then body validation, then the handler. Failures short-circuit and are
  rendered by the endpoint's error policy.
- **All invalid inputs are reported together.** Path and query errors are
  combined into one `Invalid_input`, and independent request decoders
  accumulate.
- **Every endpoint has an exception boundary.** An exception escaping a
  handler is logged with the endpoint's operation id and rendered by its error
  policy as an unexpected infrastructure failure. Lwt cancellation passes
  through.
- **The whole stack has an exception boundary.** `Server` also wraps its
  middleware and the router, so an exception outside an endpoint is rendered as
  a `server`/`middleware` infrastructure failure instead of Dream's HTML error
  page. Pass `~error_responder` to keep an application's error body.
- **Routing misses are JSON, not Dream defaults.** A path that matches no
  endpoint answers `404`, and a known path requested with an unsupported method
  answers `405` with an `Allow` header listing the available methods. Both use
  the server's error responder, so clients always receive the documented error
  shape.
- **HEAD mirrors GET.** A `HEAD` request to a `GET` endpoint runs the same
  handler and returns the same status and headers with no body. Elsewhere it
  receives the same `404`/`405` answer as any other unsupported method.
- **Statuses are a framework decision.** `Error_policy` maps each error to a
  status once; the documented error responses are derived from the same match,
  so the OpenAPI catalogue cannot drift. Public endpoints do not document 401
  or 403, and request errors are documented only where a body is read.
- **Security headers are on by default.** `Server.handler` adds HSTS, `nosniff`,
  a referrer policy, `X-Frame-Options`, and a framing-only CSP to every
  response. `Server_settings.security_headers` (or `SECURITY_HEADERS=false`)
  selects {!Security_headers.none} for a deployment that sets them at the edge.
  `Rate_limit.middleware` provides per-key limiting for expensive routes.
- **Construction fails fast.** Duplicate routes, duplicate operation ids,
  duplicate parameters, repeated route parameter names, and conflicting
  security scheme definitions raise `Invalid_argument` when the endpoint list
  is assembled, not on the first request.
- **A request can be bounded end to end.** With `request_timeout_seconds` set,
  the handler runs inside `App_effect.run_with_deadline`, so a database query or
  an outbound call reads the remaining budget with `App_effect.remaining` and
  bounds itself with `App_effect.within_deadline`. A request that outlives the
  deadline is cancelled and rendered as a retryable timeout.
- **Telemetry is a value, not a global.** A `Server` span is recorded per
  request, named by the matched operation id when one matched, and installed as
  the ambient `App_telemetry.t` so database and client calls report against it.
  Its attributes use the route template ([http.route]) rather than the concrete
  path, so they stay low-cardinality; an unmatched request reports `url.path` so
  a 404 is still debuggable. The span, the `X-Trace-Id` response header, and the
  access log share one trace id, and the log also carries the request id. An
  incoming W3C `traceparent` continues the caller's trace, and an outgoing client
  request carries a `traceparent` naming its span, so a distributed request is
  one trace. The default telemetry is a no-op, so nothing is emitted until an
  adapter is passed to `Server.run ~telemetry`.

## Error policy

The default policy answers `{"error": message, "code": code}` and, for validation
failures, adds `"details": [{"field", "message"}, ...]`. The `code` is a stable
value derived from the error constructor (`not_found`, `conflict`, `invalid_input`,
`unauthorized`, `forbidden`, `too_many_requests`, `unavailable`, `internal_error`,
`malformed_body`, `payload_too_large`, `unsupported_media_type`, or a registered
application error's name), so a generated client can branch on it rather than on
the message. Its schema is registered as the `ErrorMessage` component, with `code`
as a closed union. An API with its own error format supplies a policy once and
passes it to every builder:

```ocaml
(* An API whose error body is { "message": ... }. *)
let error_schema =
  `Assoc
    [
      ("type", `String "object");
      ("properties", `Assoc [ ("message", `Assoc [ ("type", `String "string") ]) ]);
    ]

let error_body error = `Assoc [ ("message", `String (Error_policy.error_message error)) ]

let request_error_body error =
  `Assoc [ ("message", `String (Error_policy.request_error_message error)) ]

let policy = Policy.make ~schema:error_schema ~error_body ~request_error_body ()
```

Pass `~request_error_status` once when changing request-error statuses. The
constructor uses the same mapping for runtime responses and documentation,
and preserves infrastructure-error logging. Status mappings should depend on
error constructors, not diagnostic text. The same `Policy.make` accepts
`~error_responses` for a restricted catalogue and `~respond_error` for a
custom responder, as the health probes do.

### Application-defined errors

`App_error` also carries an application-defined error, and the web layer maps
its name to an HTTP status. The registry is an immutable value, so build it
before the endpoints and pass it to each policy:

```ocaml
let registry =
  Error_policy.empty_registry
  |> Error_policy.register ~name:"workspace_quota_exceeded"
       ~status:`Payment_Required ~description:"Workspace quota exceeded"

let quota_policy =
  Policy.make ~registry ~schema:error_schema ~error_body ~request_error_body ()

let no_room =
  App_error.application ~name:"workspace_quota_exceeded"
    ~message:"the workspace has no room for another entry"
```

The policy documents every registered status, `status_of_error ~registry`
answers it, and `guard`/`respond_error` render the message. An unregistered
name is treated as an unexpected server error, and re-registering a name with
different metadata raises `Invalid_argument`. Because the registry is a value
and not process-global state, two APIs in one process cannot observe each
other's registrations and a test needs no process isolation. The status
catalogues are single-case tables: the description documented in OpenAPI and
the status `status_of_error` answers with come from one value, so they cannot
drift.

## Middleware

`Server.handler` and `Server.run` accept `?middleware`, a list of
`Dream.handler -> Dream.handler` wrappers applied around the router. They run
inside request correlation, logging, the exception boundary, and the body
limit, so each entry can read `Request_id.current`, is logged with its final
status, and has its exceptions rendered through the server's error responder.
The first list entry is outermost:

```ocaml
(* Two pass-through middlewares standing in for real ones. *)
let metrics : Dream.middleware = fun next request -> next request
let resolve_tenant : Dream.middleware = fun next request -> next request

let serve_with_middleware ~service =
  Server.run ~middleware:[ metrics; resolve_tenant ] ~title:"Items API"
    Server_settings.default (endpoints ~service)
```

The server's fallback errors share the endpoint error policy. Pass the same
`Policy.make` (built with `~registry` and the API's body functions) as
`~policy`; `Server.handler` uses its responder for `404`, `405`, and any
exception escaping middleware or routing. `~error_responder` remains an
explicit override.

Non-contract routes are mounted with `~routes`, after the typed endpoints and
before the JSON fallbacks, for static assets, redirects, or probes. Pass
`~docs:false` to leave `/openapi.json` and `/docs` to those routes.

```ocaml
let serve_with_home ~service =
  Server.run ~policy
    ~routes:[ Dream.get "/" (fun _ -> Dream.respond "hello") ]
    ~docs:false ~title:"Items API" Server_settings.default (endpoints ~service)
```

CORS is configurable independently of `CORS_ALLOW_ORIGIN` through
`Server.cors ~allow_methods ~allow_headers ~expose_headers
~allow_credentials ~max_age_seconds ()`. The defaults mirror the environment:
the framework's methods, request headers, and exposed `X-Request-Id` and
`X-Trace-Id` headers.
Add an application header such as `Idempotency-Key` to `allow_headers`, or an
emitted header such as `X-Total-Count` to `expose_headers`, or browsers will
reject the request or hide the value.

## Codec composition

See the [step-by-step guide](../docs/product/error-policies-and-codecs.md)
and [runnable example](examples/codec_policy_example.ml) for a complete endpoint.

For DTO modules with `type t`, `of_yojson` or `to_yojson`, and `openapi_schema`,
construct codecs without repeating the generated function names. For a derived
`type t`, expose `let openapi_schema = t_openapi_schema`:

```ocaml
module Create_item = struct
  type t = { name : string } [@@deriving of_yojson { strict = true }, openapi_schema]

  let openapi_schema = t_openapi_schema
end

module Item_json = struct
  type t = { id : string; name : string } [@@deriving to_yojson, openapi_schema]

  let openapi_schema = t_openapi_schema
  let of_domain (item : Item.t) = { id = Int64.to_string item.id; name = item.name }
end

let validate_item (wire : Create_item.t) =
  Validation.string ~trim:true ~field:"name"
    [ (Validation.nonempty, "must not be empty") ]
    wire.name

let request =
  Api_codec.Request.of_module (module Create_item) ~validate:validate_item

let response =
  Api_codec.Response.of_module (module Item_json)
  |> Api_codec.Response.contramap Item_json.of_domain
```

Validation stays explicit; use `~validate:Validation.valid` for a wire value that
needs no domain conversion. `Response.contramap` preserves the schema and also
works with codecs constructed using `make`. Compose it with `list` and `wrap`
for collections and envelopes. Existing DTOs with named record types can keep
using `make`; they do not need adapter modules just to use these helpers.

## Responses and request bodies

A success response is the required `~response`, a value built by
`Response.json`. It carries the codec together with its status,
description, and emitted headers, so a builder's success shape is one argument.
The description defaults to the codec's registered OpenAPI component name, and
the status defaults to `OK`. A `204` uses `No_content` on any method. Headers go
inside `Response.json`, built with `Response.header ~name ~value:('output -> string)`
for a fixed value or one computed from the handler's output (`Location`, `ETag`,
`X-Total-Count`); a fixed header is just `~value:(fun _ -> "...")`.
A body codec wrapped in `Api_codec.Request.optional` passes `None` to the handler
when the request has no body and documents `requestBody.required` as `false`;
`Api_codec.Request.no_body` never reads the body, passes `()`, and documents none,
for a `POST` that only triggers an action. Every builder accepts `~description` and
`~deprecated`, recorded on the operation. Body builders accept `~max_body_bytes`
to override the server's `MAX_JSON_BODY_BYTES` for one endpoint, for uploads
that are legitimately larger or for endpoints that should stay small.

## Schema derivation

`[@@deriving openapi_schema]` derives a schema for a record or for a variant.
A variant whose constructors are all nullary becomes a string `enum`. A variant
with payloads becomes a `oneOf` of tagged arrays that matches the
`ppx_deriving_yojson` encoding, `["Constructor", arg, ...]`, with an inline
record argument rendered as an object. Rename a constructor with
`[@openapi.name "..."]`. Field constraints become JSON Schema keywords:
`[@openapi.format "..."]`, `[@openapi.description "..."]`,
`[@openapi.pattern "..."]`, `[@openapi.min "0"]`, `[@openapi.max "100"]`,
`[@openapi.minLength "1"]`, `[@openapi.maxLength "10"]`, `[@openapi.minItems ...]`,
`[@openapi.maxItems ...]`, and `[@openapi.enum "a,b,c"]`. Constraints on an
`option` field are applied to the concrete branch of its `anyOf`.

`[@openapi.brand "ProjectId"]` names a field's scalar as a shared, branded
component: `ProjectId`, `UserId`, and the other identifiers are declared this way
in the feature DTOs. The brand follows an `option` into its concrete branch and a
list into its items, so `parent_id : Id.t option` and `owners : Id.t list` brand
the id rather than the container. The component is named by kind, so a client can
tell a `ProjectId` from a `UserId`. The endpoint-parameter helper
`Scalar_codec.brand ~component` does the same for path and query parameters.

## Settings

`Server_settings` is a plain record: build one with `Server_settings.make` or
start from `Server_settings.default`. The core `Orest_web` library does not depend
on `env_config`. Applications that want the documented environment variables
depend on the optional `orest_web_env` library and call `Orest_web_env.settings`,
an `Env_config.t` that reads `INTERFACE`, `PORT`, `CORS_ALLOW_ORIGIN`,
`CORS_ALLOW_METHODS`, `CORS_ALLOW_HEADERS`, `CORS_EXPOSE_HEADERS`,
`CORS_ALLOW_CREDENTIALS`, `CORS_MAX_AGE_SECONDS`, `MAX_JSON_BODY_BYTES`,
`REQUEST_TIMEOUT_SECONDS`, and
`SHUTDOWN_TIMEOUT_SECONDS`, with defaults. An application embeds it in its own
`Env_config` specification.

With a non-wildcard `CORS_ALLOW_ORIGIN` (a single origin or a comma-separated
allow-list), the request's `Origin` is echoed back when it is allowed, and
responses add `Vary: Origin`, `Access-Control-Allow-Credentials`, and
`Access-Control-Expose-Headers: X-Request-Id, X-Trace-Id` so browser clients can
read the correlation ids; preflight answers add `Access-Control-Max-Age`. The wildcard
default omits credentials and `Vary`, so configure an explicit origin for
credentialed browser clients.

## Testing

`Orest_web_testing.Http_harness` runs requests through any Dream handler with
`Dream.test` and returns a plain `reply`. The framework's own tests live in
`test/` next to this file and depend on nothing from any application; they are
the reference for how each guarantee above is exercised.

`Orest_web_testing.Http_assert` adds status, exact JSON, case-insensitive header,
and field-validation assertions. Failures include the response body. See the
[usage guide](../docs/product/http-test-assertions.md) for examples and
comparison semantics.

`Orest_web_testing.Openapi_assert` validates a generated OpenAPI document
structurally: every `$ref` resolves, operation ids are unique, each operation
documents a success response, path parameters match their template, security
schemes are defined, and JSON request bodies carry a schema. `make check` runs it
against the full application contract from `test/openapi_contract_test.ml`, and
the framework validates its own generated documents in `test/openapi_test.ml`.

`Json_schema` validates a JSON value against the subset of JSON Schema the
schema derivation emits, and `Orest_web_testing.Conformance` applies it to the
contract: `Conformance.send` runs a request through the HTTP harness and
validates the response body against the matched operation's documented schema,
and `Conformance.check_request` does the same for a request body. An application
test that goes through the harness therefore fails when a handler's response
drifts from the contract, not a generated client; the app's `Harness.send` wraps
`Conformance.send` for exactly that reason. See
[the executable contract](../docs/product/executable-contract.md).

## Dependencies

`app_kernel` (`App_error`, `App_effect`), `validation_support`, `api_contract`,
`openapi_document`, `openapi_schema_runtime`, `ptime`, Dream, Lwt, and Yojson.
Nothing from any application's domain, ports, or persistence, and nothing from
`env_config`: environment parsing lives in the optional `orest_web_env` library,
and serving lives in `orest_web_runtime`. The reusable libraries are packaged
together as `orest-web` (`orest-web.runtime` is the serving half); run
`dune build -p orest-web` to build only them.

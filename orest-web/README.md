# orest_web

A small, typed HTTP framework for JSON APIs and server-rendered applications
(HTML pages, redirects, HTML forms, and cookie sessions; see [ADR 0005](../docs/decisions/0005-server-rendered-applications.md)).
The core `orest-web` library owns the typed-endpoint DSL:
typed routes and parameters, request decoding, authentication policies,
endpoint compilation with an exception boundary, a shared error policy with a
derived OpenAPI catalogue, and the success/error response values. Serving lives
in the separate `orest-web.runtime` library: the standard middleware stack, the
listening socket (served by the `orest-http-cohttp` backend over
`cohttp-lwt-unix`), drained shutdown, CORS, security headers, rate limiting,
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

## Quickstart

A complete API in one file: a typed path parameter, a validated JSON body, JSON
responses, and an OpenAPI document served at `/docs`.

```ocaml
open Orest_web
open Orest_web_runtime

type greeting = { message : string } [@@deriving response_codec]

let nonblank ~field value =
  Validation.string ~field [ (Validation.nonempty, "can't be blank") ] value

type greeting_request = { name : string [@validate nonblank] } [@@deriving request_codec]

let name = Route.param ~name:"name" Scalar_codec.string

let say_hello =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"sayHello" ~security:Authentication.Security.public
       ~response:(Response.json greeting_response)
       Route.(root / "hello" /: name))
    (fun name () -> App_effect.return { message = "Hello, " ^ name })

let create_greeting =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~operation_id:"createGreeting" ~security:Authentication.Security.public
       ~body:greeting_request_codec
       ~response:(Response.json ~status:`Created greeting_response)
       Route.(root / "greetings"))
    (fun () { name } -> App_effect.return { message = "Hello, " ^ name })

let () =
  Lwt_main.run
    (Server.run ~title:"Hello API" Server_settings.default [ say_hello; create_greeting ])
```

A handler takes the route's parameters, then the authentication context (`()` for a
public endpoint), and — for `post`, `put`, and `patch` — the validated body, and returns an `App_effect.t`
([explained below](#handlers-return-an-app_effectt)). Build it as an executable:

```dune
(executable
 (name main)
 (preprocess
  (pps ppx_deriving_yojson orest-web.ppx_openapi_schema))
 (libraries
  orest-web
  orest-web.runtime
  orest-web.app_kernel
  orest-web.openapi
  orest-web.validation_support
  lwt.unix
  yojson))
```

```sh
dune exec ./main.exe
curl localhost:8080/hello/ada
curl -X POST localhost:8080/greetings -H 'Content-Type: application/json' -d '{"name":"ada"}'
curl -X POST localhost:8080/greetings -H 'Content-Type: application/json' -d '{"name":""}'
open http://localhost:8080/docs
```

The last `POST` answers `422` and names the `name` field. `make check` builds the
code in this section with this stanza exactly as written (`make quickstart-check`), so
neither can drift. The sections below add
authentication, query parameters, shared route prefixes, and custom errors. For a
project laid out with a library, an entry point, and an in-process test, copy the
[starter](examples/starter/README.md).

### Handlers return an `App_effect.t`

A handler does not return its response body. It returns `'a App_effect.t`, which is
`('a, App_error.t) result Lwt.t`: a promise that ends in either the value to send
(`Ok`) or an application error (`Error`). It is a promise so that a handler can wait
on a database or another service without blocking the server. The framework waits for
it, then renders `Ok value` with the spec's `~response` and `Error error` with the
error policy.

`App_effect.return` is not a statement that ends the function, as `return` is in
Python or JavaScript. It is an ordinary function that wraps a value you already have
into an effect that succeeds with it. A handler's last expression is its answer.

| In FastAPI | In orest-web | Answers |
| --- | --- | --- |
| `return {"message": "hi"}` | `App_effect.return { message = "hi" }` | the spec's status, `200` by default |
| `raise HTTPException(404)` | `App_effect.fail (App_error.Not_found "greeting")` | `404`, `{"code": "not_found", ...}` |
| `user = await load(id)` | `let* user = load id in ...` | the next line, or the first error |

`let*` comes from `let open App_effect.Syntax in`. It waits for an effect and binds its
value, and if the effect failed, the handler stops there and answers that error. The
same `App_error` constructors map to fixed statuses everywhere: `Not_found` is `404`,
`Conflict` `409`, `Forbidden` `403`, and `Invalid_input` `422`. The
[error policy](#error-policy) lists them all. Do not raise an exception to answer an
error: an exception escaping a handler is answered as a `500` with
`"code": "internal_error"`, which tells the client nothing.

```ocaml
let known_names = [ "ada"; "grace" ]

(* A lookup that may fail; a real one would query a database. *)
let find_name name : string App_effect.t =
  if List.mem name known_names then App_effect.return name
  else App_effect.fail (App_error.Not_found "greeting")

(* GET /greetings/:name: 200 for a known name, 404 otherwise. *)
let find_greeting =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"findGreeting" ~security:Authentication.Security.public
       ~response:(Response.json greeting_response)
       Route.(root / "greetings" /: name))
    (fun name () ->
      let open App_effect.Syntax in
      let* name = find_name name in
      App_effect.return { message = "Hello, " ^ name })
```

Add `find_greeting` to the list passed to `Server.run` to serve it.

## What an API writes

Every OCaml block on this page is compiled by `make check`, as one module that builds
from the first block to the last, so the examples cannot drift from the API.

To start a new API, copy the [starter](examples/starter/README.md): a small notes
service with a library, a server entry point, and an in-process test, built and tested
by `make check`. For a complete example with validation, authentication, and HTTP
assertions, follow the
[executable endpoint tutorial](../docs/product/type-indexed-endpoint-tutorial.md),
and for the body and response types the
[codec tutorial](../docs/product/codec-derivers-tutorial.md). Their OCaml blocks are
compiled and run by `make docs-examples` and `make check`.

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
[@@deriving response_codec]

let item_of_item (item : Item.t) = { id = Int64.to_string item.id; name = item.name }
let item_codec = Api_codec.Response.contramap item_of_item item_response
let id = Route.param ~name:"id" Scalar_codec.id

let endpoints ~(service : item_service) =
  [
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~operation_id:"getItem" ~response:(Response.json item_codec)
         ~security:Authentication.Security.public
         Route.(root / "items" /: id))
      (fun id () -> service.get id);
  ]
```

A handler receives the route's path parameters and query inputs, then the
authentication context (`()` for a public endpoint), then the body (`()` for a `get`
or `delete`).

The composition root hands the endpoints to `Server`:

```ocaml
let serve ~service =
  Server.run ~title:"Items API" Server_settings.default (endpoints ~service)
```

`Server.run` builds the standard stack, listens on the configured interface
and port, and drains in-flight requests on `SIGINT` or `SIGTERM`. Tests use
`Server.handler` with the same arguments and drive it in-process through
`Orest_web_testing.Http_harness`.

## Shared prefixes, tags, and authentication

A path prefix shared by a resource is a `Route.scope`. Its parameters are declared
once and become each handler's leading arguments:

```ocaml
let project_id = Route.param ~name:"project" Scalar_codec.id
let entry_id = Route.param ~name:"entry" Scalar_codec.id
let project route = Route.scope Route.(root / "api" / "projects" /: project_id) route

(* Pattern /api/projects/:project/entries/:entry: the prefix's parameter comes first. *)
let get_entry =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"getEntry"
       ~response:(Response.json Api_codec.Response.string)
       ~security:Authentication.Security.public
       (project Route.(root / "entries" /: entry_id)))
    (fun project entry () ->
      App_effect.return (Printf.sprintf "entry %Ld of project %Ld" entry project))
```

The prefix is a function rather than a value so its route type stays polymorphic;
`Route.scope` documents why, and rejects a parameter declared on both sides.

Authentication, tags, and the error policy are arguments of every endpoint, so what an
operation requires and how it is documented are visible where it is declared. A feature
names its shared values once and passes them by name:

```ocaml
(* A real service verifies the token and loads the user in this function. *)
let scheme =
  Authentication.bearer (fun token ->
      if String.equal token "secret" then App_effect.return "ada"
      else App_effect.fail App_error.Invalid_credentials)

let item_endpoints ~(service : item_service) =
  let auth = scheme.required and tags = [ "Items" ] in
  [
    Endpoint.implement ~auth
      (Spec.get ~tags ~operation_id:"getItem" ~response:(Response.json item_codec)
         ~security:(Authentication.security auth)
         Route.(root / "api" / "items" /: id))
      (fun id _user -> service.get id);
  ]
```

The framework's [core HTTP test](test/core/http_core_test.ml) applies
`Spec.Scope` the same way.

`Authentication.make ~security resolve` is the general policy: `resolve` reads anything
on the request, and `security` is what the contract documents. A signed session cookie
is documented with `Authentication.Security.cookie` (an OpenAPI `apiKey` scheme
`in: cookie`) and read with `Http.cookie`; verifying the signature is the
application's code:

```ocaml
let session = Authentication.Security.cookie ~cookie:"session_token" ()

(* A real application verifies the signed value and loads the user here. *)
let signed_in =
  Authentication.make ~security:session.required (fun request ->
      match Http.cookie request "session_token" with
      | None -> App_effect.fail App_error.Missing_token
      | Some value when String.ends_with ~suffix:"--signature" value ->
          App_effect.return "ada"
      | Some _ -> App_effect.fail App_error.Unauthorized)

(* A handler receives only its context, so a controller that reads the request's
   method, target, peer, or other cookies takes the whole request as its context. *)
let whole_request =
  Authentication.make ~security:Authentication.Security.public App_effect.return
```

A typed `Client` sends its token as that cookie (`Cookie: session_token=<token>`).

## Query and header inputs

A record of query and header inputs derives its decoder with
`[@@deriving request_decoder]`, which defines `<type>_decoder`. Each field is one
input, and its type chooses which kind: `t option` is optional, `t list` is a repeated
query parameter, `t [@default e]` is optional with a fallback, and a plain `t` is
required. `[@key "q"]` renames a field on the wire, `[@header "X-Name"]` reads a
header instead of the query, and `[@openapi.description]` documents the field.
`[@codec e]` gives the field's `Scalar_codec.t`. It can be left out for `string`,
`int`, `int32`, `int64`, `float`, and `bool`. Every field encodes from its own getter,
so the client direction round-trips by construction:

```ocaml
let status_codec = Scalar_codec.enumeration ~print:Fun.id [ "open"; "closed" ]

type item_filter = {
  status : string option; [@codec status_codec] [@openapi.description "Filter by status"]
  search : string option; [@key "q"]
  limit : int; [@default 20]
  tenant : string; [@header "X-Tenant"]
}
[@@deriving request_decoder]

(* The decoded record is one more handler argument, after the path parameters. *)
let list_items =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"listItems"
       ~response:(Response.json (Api_codec.Response.list item_codec))
       ~security:Authentication.Security.public
       Route.(root / "items" /? item_filter_decoder))
    (fun (_ : item_filter) () -> App_effect.return [])
```

`[@decoder e]` reads a field with a whole `Request_decoder.t` instead. This is how a
value that spans several inputs, such as a page built from `limit` and `offset`, joins
the record. A decoder for a type the record cannot describe is written by hand with
`Request_decoder`'s applicative syntax.

## Modules

The core modules are under `Orest_web`; the serving modules (`Server`,
`Server_settings`, `Cors`, `Security_headers`, `Rate_limit`, `Request_log`,
`Request_telemetry`, `Request_trace`, `Request_deadline`, `Router`, `Signals`,
`Server_shutdown`, `Health`, `Api_docs`, `Contract_mock`, `Conditional_get`,
`Compression`) are under
`Orest_web_runtime`.

| Module | Owns |
| --- | --- |
| `Http` | The transport-neutral request and response the core runs over: the method, the request target and path, the peer address, headers, cookies (RFC 6265 pairs, values never decoded), query, matched path parameters, a pull-stream body, the request id, the body limit, and the idempotency store in; status, headers (repeated names such as `Set-Cookie` kept), and a body sent whole or written as it is produced out, built with `json`, `html`, `bytes`, `redirect`, `empty`, or `stream`. `Http.handler` and `Http.middleware` are the handler types every layer shares, and `Http.test` runs a handler in-process. |
| `Form_data` | HTML form bodies: `parse_urlencoded`, `parse_multipart ~boundary` (RFC 7578, written in the core), and `encode`. A form is ordered fields and files with repeated names allowed, so `user[ids][]=1&user[ids][]=2` arrives as two fields; nesting bracketed names is left to the application. |
| `Sse` | Server-Sent Events: the `event` a handler sends (data, name, id, retry), the producer `Sse.t` it returns for `Response.events`, and the `text/event-stream` wire format, written by `format` and read back by `parse`. |
| `Page` | Cursor pagination: typed opaque cursors (`cursor`, `int_cursor`, `string_cursor`), the `cursor` and `limit` query inputs (`query`), the page envelope (`response`), and `of_rows` for a `limit + 1` fetch. |
| `Idempotency` | Idempotency keys for `post`/`patch ~idempotent:true`: the store interface the server keeps them in, and `memory`, the store for one instance. |
| `Route` | Typed route patterns. `Route.(root / "items" /: id)` has a type that lists its path parameters as leading handler arguments; the route pattern, the OpenAPI parameters, and the decoder come from that one value. `Route.scope` prepends a shared parameterized prefix, and `/?` adds a `Request_decoder` as one more argument for query and header inputs. `Route.format` is the client direction: from the same arguments it renders the path, query, and headers that `Route.apply` reads back. Rejects malformed segments and repeated parameter names, within a route and across `scope`. |
| `Scalar_codec` | The scalar wire codecs shared by path parameters and query/header inputs: `string`, `nonempty_string`, `int`, `int32`, `int64`, `id`, `float`, `bool`, `uuid`, `date`, `date_time`, `enumeration`, `or_else`, and `refine`/`map` for opaque domain types. Every codec also prints: `print` is a right inverse of `parse`, so `map` and `refine` take the inverse conversion (`map Entry_id.of_int64 Entry_id.to_int64 id`) and a client renders exactly what the server parses back. |
| `Request_decoder` | Query and header inputs built from `Scalar_codec`. Decoders compose applicatively: independent decoders combined with `and+` are all evaluated and their errors reported together, and `default` supplies a value for an optional parameter. A decoder joins a route with `Route.( /? )`, so its value is a handler argument after the path parameters. `[@@deriving request_decoder]` builds one from a record, one field per input. Decoders also encode: `('r, 'a) t` reads an `'a` from a request and writes an `'r` back, and `field` names the getter each input of a record encodes from. |
| `Api_codec` | Request codecs (decode, encode, validate, and schema; `make` for a JSON body, `form` for a URL-encoded or multipart one) and response codecs (encode, decode, and schema), with `Response.list` and `Response.wrap` for arrays and single-key envelopes. Both work in both directions: a request codec encodes the wire value a client sends, and a response codec `('domain, 'wire) t` decodes the wire value a client receives, so `contramap` needs no inverse. |
| `Authentication` | `make ~security resolve`, the general policy over the whole request, and the policies built with it: `public`, and `optional` and `required` policies for an `Authorization` scheme. A policy's type is the context the handler receives; its security is derived into the contract and the OpenAPI security scheme. `Authentication.scheme` bundles the two authenticating policies for one scheme; `Authentication.bearer` does the same for the standard HTTP bearer form, which generated clients format themselves. A policy may accept several wire schemes (`~accept`) while documenting one. `Authentication.Security` is the documented half alone, for a spec, which needs no `authenticate` function; `Security.cookie` documents a credential carried in a cookie. |
| `Response` | Success responses (`json`, carrying codec, status, description, and headers in one value; `no_content`, an empty `204`; `http`, a complete `Http.response` the handler builds, documented as `default`), response `header`, and the metadata-only `documented` response used in catalogues. Every spec builder takes a required `~response`, so a `204` and a JSON body are chosen the same way. `('output, 'wire) success`: a server renders the handler's `'output`, a client decodes the `'wire`. |
| `Spec` | An endpoint described without its handler: method, route (with its query inputs), documented security, body codec, response, error policy, and operation metadata, from which the `Api_contract.operation` is derived. One builder per method (`get`, `post`, `put`, `patch`, `delete`); the `~body` codec of `post`/`put`/`patch` decides whether the request must carry a body, and `get`/`delete` have the `unit` body. The success representation comes from the required `~response`, so `Response.no_content ()` makes any of them a body-less `204`. Every builder accepts `~description` and `~deprecated`. `Spec.any` and `Spec.contracts` build a contract from a list of specs without wiring any service; `Spec.reformat` checks a spec's route codecs. |
| `Endpoint` | `Endpoint.implement ~auth spec handler` is the only way to build an endpoint: it attaches a handler and the authentication policy that enforces the spec's documented security (rejecting a policy that documents anything else), and compiles a transport-neutral handler (`Endpoint.handle : t -> Http.request -> Http.response Lwt.t`) with an exception boundary. `Endpoint.defer` is the same pairing with the policy and handler left as functions of their dependencies, so a list of deferred endpoints yields its specs (`Endpoint.spec`) before anything is wired and its endpoints (`Endpoint.bind`) after: one list for the contract and the server. |
| `Error_policy` | How errors are answered and documented: the policy value built by `make` (error body and status functions, from which the catalogue is derived, and optional `respond` hooks that answer an error with any response, such as an HTML page or a redirect), the framework's status of every application and request error, an immutable value-based registry for application-defined errors, the exception boundary `guard`, and infrastructure-failure logging. |
| `Request_trace` | The trace and span id of the current request, set by the telemetry middleware; `current` exposes it to code and the `X-Trace-Id` header returns it. |
| `Request_log` | The access log: one aligned line per request with time, status (colored on a terminal), duration, request id, trace id, method, and target last (its length varies). |
| `Request_body` | Bounded JSON and form body decoding, under the endpoint's `max_body_bytes` or else the server's body limit. |
| `Client` (`orest-web.client`) | The client interpreter: `Client.call client spec` takes the handler's arguments minus the context, formats the route and encodes the body with the spec's codecs, sends the exchange over any `Api_client.transport`, and decodes the answer with the spec's response codec. See [the OCaml client](../docs/product/ocaml-client.md). |
| `Request_id` | `X-Request-Id` correlation. |
| `Endpoint_operation` | The operation id and route template `Router.handler` records on a request for telemetry. |
| `Cors` | The cross-origin policy and middleware. |
| `Security_headers` | Response security headers (HSTS, `nosniff`, referrer policy, frame options, CSP); applied by `Server.handler` and configurable through `Server_settings`. |
| `Rate_limit` | An in-memory fixed-window limiter; `middleware` answers `429` with a `Retry-After` header. |
| `Conditional_get` | `ETag`s for successful `GET`s and `304 Not Modified` for a matching `If-None-Match`; applied by `Server.handler` unless `~etag:false`. |
| `Compression` | gzip for textual responses a client accepts it for, with `Vary: Accept-Encoding` and a `-gzip` validator; applied by `Server.handler` unless `~compression:false`. |
| `Server_settings` | Plain server settings with `default` and `make`; the environment-backed specification lives in the optional `orest_web_env` library. |
| `Router` | The segment-trie router over `Http.handler`: literal, `:param`, and trailing `/**` segments; `routes` and `handler` serve `Endpoint.t` lists, and `404`, `405` (with `Allow`), and `HEAD` fallbacks are answered by the error policy. |
| `Server` | `handler` (the standard stack: correlation, logging, CORS, body limit, typed endpoints, optional docs, extra routes, and a top-level exception boundary) and `run`, which serves it over `Orest_http_cohttp.serve` (optionally with `~reuse_port`). `handler`/`run` take `~policy` so the endpoint error policy also renders `404`, `405`, and middleware failures; `~routes` mounts extra `Router.route`s before the fallbacks, and `~docs:false` leaves `/openapi.json` and `/docs` unmounted. |
| `Signals` | SIGINT/SIGTERM handling for drained shutdown. |
| `Server_shutdown` | Tracks in-flight requests so shutdown can wait for them. |
| `Request_deadline` | The per-request deadline watchdog: runs the handler with `App_effect.run_with_deadline` and cancels and renders a timeout when the budget is spent. |
| `App_telemetry` / `Request_telemetry` | One `Server` span per request, named by the matched operation id and reported with `http.route` (the route template, not the concrete path), `request.id`, and the response status; the ambient `App_telemetry.t` is what database and client calls record against. |
| `Contract_mock` | An `Http.handler` generated from an `Api_contract.operation` list, answering each operation with an example of its documented success response. |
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
  a `server`/`middleware` infrastructure failure instead of a
  server's default error page, using the error policy passed as `~policy`.
- **Routing misses use the error policy, not server defaults.** A path that
  matches no endpoint answers `404`, and a known path requested with an
  unsupported method answers `405` with an `Allow` header listing the available
  methods. Both use the server's error responder, so clients receive the
  documented JSON error shape, or the page an `Error_policy.make ~respond` hook
  renders.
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
failures and body fields of the wrong shape, adds
`"details": [{"field", "message"}, ...]`. The `code` is a stable
value derived from the error constructor (`not_found`, `conflict`, `invalid_input`,
`unauthorized`, `forbidden`, `too_many_requests`, `unavailable`, `internal_error`,
`malformed_body`, `payload_too_large`, `unsupported_media_type`, or a registered
application error's name), so a generated client can branch on it rather than on
the message. Its schema is registered as the `ErrorMessage` component, with `code`
as a closed union. An API with its own error format supplies a policy once and
passes it to every spec builder:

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

let policy = Error_policy.make ~schema:error_schema ~error_body ~request_error_body ()
```

Pass `~error_status` or `~request_error_status` once when changing statuses. The
constructor uses the same mapping for runtime responses and documentation,
and preserves infrastructure-error logging. Status mappings should depend on
error constructors, not diagnostic text. `~error_responses` replaces the derived
catalogue for a surface that documents its few answers in its own words, as the
health probes do.

A server-rendered application answers some errors with a page rather than a JSON
body. `~respond` (and `~respond_request_error` for body errors) returns
`Some response` to answer instead, or `None` to keep the JSON body. The hook runs
after infrastructure failures are logged, and `Server.handler ~policy` uses it for
its `404`, `405`, and escaped exceptions too:

```ocaml
let html_policy =
  Error_policy.make
    ~respond:(fun _request error ->
      match error with
      | App_error.Missing_token -> Some (Http.redirect "/session/new")
      | App_error.Not_found _ ->
          Some (Http.html ~status:`Not_Found "<h1>Page not found</h1>")
      | _ -> None)
    ()
```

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
  Error_policy.make ~registry ~schema:error_schema ~error_body ~request_error_body ()

let no_room =
  App_error.application ~name:"workspace_quota_exceeded"
    ~message:"the workspace has no room for another entry"
```

The policy documents every registered status, `status_of_error ~registry`
answers it, and the policy's responder renders the message. An unregistered
name is treated as an unexpected server error, and re-registering a name with
different metadata raises `Invalid_argument`. Because the registry is a value
and not process-global state, two APIs in one process cannot observe each
other's registrations and a test needs no process isolation. The status
catalogues are single-case tables: the description documented in OpenAPI and
the status `status_of_error` answers with come from one value, so they cannot
drift.

## Streams, caching, pagination, and idempotency

**Server-Sent Events.** `Response.events codec` makes a `GET` a stream: the handler
returns an `Sse.t`, a producer given `send`, and each event's data is encoded with the
codec and written as soon as it is sent. A comment goes out after 15 seconds of
silence (`~keep_alive`) so proxies keep the connection open, and the stream ends when
the producer does or the client leaves. The contract documents `text/event-stream`
with the schema of one event's data.

```ocaml
let countdown =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"countdown" ~security:Authentication.Security.public
       ~response:(Response.events Api_codec.Response.string)
       Route.(root / "countdown"))
    (fun () ->
      App_effect.return
        (Sse.make (fun send ->
             Lwt_list.iter_s
               (fun n -> send (Sse.event ~id:(string_of_int n) (string_of_int n)))
               [ 3; 2; 1 ])))
```

**ETags and compression.** `Server.handler` tags every `200` answer to a `GET` with a
digest of its body and answers a matching `If-None-Match` with `304`
(`Conditional_get`), and gzips textual bodies of 1 KiB or more for clients that accept
it (`Compression`). A handler's own `ETag` header wins. Both leave a stream alone, and
`~etag:false` or `~compression:false` turns either off. Caching policy stays the
application's: add `Cache-Control` with `Response.header`.

**Cursor pagination.** `Page.query cursor` adds the `cursor` and `limit` query inputs,
and `Page.response codec` answers `{"items": [...], "next_cursor": ...}`. A cursor
holds the sort key of the last item sent, so the next page is "rows after that key":
fetch `limit + 1` rows and `Page.of_rows` keeps `limit` and makes the next cursor from
the last one. A forged or foreign cursor is a `422` on `cursor`.

```ocaml
let numbers =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~operation_id:"listNumbers" ~security:Authentication.Security.public
       ~response:
         (Response.json
            (Page.response
               (Api_codec.Response.contramap string_of_int Api_codec.Response.string)))
       Route.(root / "numbers" /? Page.query Page.int_cursor))
    (fun (page : int Page.request) () ->
      let after = Option.value page.after ~default:0 in
      let rows = List.init (page.limit + 1) (fun i -> after + i + 1) in
      App_effect.return (Page.of_rows Page.int_cursor ~limit:page.limit ~key:Fun.id rows))
```

**Idempotency keys.** `Spec.post ~idempotent:true` (or `patch`) lets a client send an
`Idempotency-Key` and retry safely: the first request with a key runs and its answer
is kept; a retry with the same key and body gets that answer back with
`Idempotent-Replayed: true`; the same key with another body is a `422`, and a retry
while the first still runs a `409`. Keys are kept per credential and per operation,
and a `5xx` is not kept, so a retry after a server failure runs again. The server keeps
them in memory by default; several instances share one through `~idempotency`, such as
the PostgreSQL store in `orest-web-qb` (`Orest_qb.Idempotency_store`).

## Middleware

`Server.handler` and `Server.run` accept `?middleware`, a list of
`Http.middleware` (`Http.handler -> Http.handler`) wrappers applied around the router. They run
inside request correlation, logging, the exception boundary, and the body
limit, so each entry can read `Request_id.current`, is logged with its final
status, and has its exceptions rendered through the server's error responder.
The first list entry is outermost:

```ocaml
(* Two pass-through middlewares standing in for real ones. *)
let metrics : Orest_web.Http.middleware = fun next request -> next request
let resolve_tenant : Orest_web.Http.middleware = fun next request -> next request

let serve_with_middleware ~service =
  Server.run ~middleware:[ metrics; resolve_tenant ] ~title:"Items API"
    Server_settings.default (endpoints ~service)
```

The server's fallback errors share the endpoint error policy. Pass the same
`Error_policy.make` (built with `~registry` and the API's body functions) as
`~policy`; `Server.handler` uses its responder for `404`, `405`, and any
exception escaping middleware or routing.

Non-contract routes are mounted with `~routes`, after the typed endpoints and
before the fallbacks, for static assets, probes, and what the contract cannot
describe: a ranged file download, say, stays a plain `Router.route`. (WebSockets
are not supported by the `orest-http-cohttp` backend.) Pass `~docs:false` to leave `/openapi.json` and `/docs` to
those routes.

```ocaml
let serve_with_home ~service =
  Server.run ~policy
    ~routes:
      [
        Orest_web_runtime.Router.get "/" (fun _ ->
            Lwt.return
              (Orest_web.Http.bytes ~status:`OK ~content_type:"text/plain" "hello"));
      ]
    ~docs:false ~title:"Items API" Server_settings.default (endpoints ~service)
```

CORS is configurable independently of `CORS_ALLOW_ORIGIN` through the `cors`
field of `Server_settings.t`, a `Cors.t` record: start from `Cors.default`
(the framework's methods, request headers, and exposed `X-Request-Id` and
`X-Trace-Id` headers) and change fields with `{ Cors.default with ... }`.
Add an application header such as `Idempotency-Key` to `allow_headers`, or an
emitted header such as `X-Total-Count` to `expose_headers`, or browsers will
reject the request or hide the value.

## Codec composition

See the [step-by-step guide](../docs/product/error-policies-and-codecs.md)
and [runnable example](examples/codec_policy_example.ml) for a complete endpoint.

For DTO modules with `type t`, `of_yojson`, `to_yojson`, and `openapi_schema`,
construct codecs without repeating the generated function names. A codec works in
both directions, for a server and a client, so it takes both JSON functions. For a derived
`type t`, expose `let openapi_schema = t_openapi_schema`:

```ocaml
module Create_item = struct
  type t = { name : string }
  [@@deriving to_yojson, of_yojson { strict = true }, openapi_schema]

  let openapi_schema = t_openapi_schema
end

module Item_json = struct
  type t = { id : string; name : string } [@@deriving yojson, openapi_schema]

  let openapi_schema = t_openapi_schema
  let of_domain (item : Item.t) = { id = Int64.to_string item.id; name = item.name }
end

let validate_item (wire : Create_item.t) =
  Validation.string ~trim:true ~field:"name"
    [ (Validation.nonempty, "must not be empty") ]
    wire.name

let request =
  Api_codec.Request.make ~decode:Create_item.of_yojson ~encode:Create_item.to_yojson
    ~schema:Create_item.openapi_schema ~validate:validate_item

let response =
  Api_codec.Response.make ~encode:Item_json.to_yojson ~decode:Item_json.of_yojson
    ~schema:Item_json.openapi_schema
  |> Api_codec.Response.contramap Item_json.of_domain
```

Validation stays explicit; use `~validate:Validation.valid` for a wire value that
needs no domain conversion. A derived `request_codec` is already a codec value; add a
rule that spans fields, or a conversion, with
`codec |> Api_codec.Request.and_then check`. `Response.contramap` preserves the schema and also
works with codecs constructed using `make`. Compose it with `list` and `wrap`
for collections and envelopes. Existing DTOs with named record types can keep
using `make`; they do not need adapter modules just to use these helpers.

## Responses and request bodies

A success response is the required `~response`, a value built by
`Response.json`. It carries the codec together with its status,
description, and emitted headers, so a spec's success shape is one argument.
The description defaults to the codec's registered OpenAPI component name, and
the status defaults to `OK`. A `204` uses `No_content` on any method. Headers go
inside `Response.json`, built with `Response.header ~name ~value:('output -> string)`
for a fixed value or one computed from the handler's output (`Location`, `ETag`,
`X-Total-Count`); a fixed header is just `~value:(fun _ -> "...")`.
A body codec wrapped in `Api_codec.Request.optional` passes `None` to the handler
when the request has no body and documents `requestBody.required` as `false`;
`Api_codec.Request.no_body` never reads the body, passes `()`, and documents none,
for a `POST` that only triggers an action. Every spec builder accepts `~description`
and `~deprecated`, recorded on the operation. Body builders accept `~max_body_bytes`
to override the server's `MAX_JSON_BODY_BYTES` for one endpoint, for uploads
that are legitimately larger or for endpoints that should stay small.

An action that chooses its answer at runtime, as a Rails controller does when it
renders a form again on a validation failure and redirects on success, returns the
whole `Http.response` with `Response.http ~media_types ()`. The server sends it
unchanged, and the contract documents it as the `default` response with a string
schema under each media type. `Http.html`, `Http.redirect` (a `302` by default),
and `Http.bytes` build it; a response may carry several `Set-Cookie` headers.

An HTML form is read with `Api_codec.Request.form`, which accepts
`application/x-www-form-urlencoded` and `multipart/form-data`, documents both, and
decodes the ordered `Form_data.t`. A wrong content type is a `415`, an unparseable
body a `400`, and the body limit applies as for JSON, so a file upload raises it
with `~max_body_bytes`:

```ocaml
type message = { body : string; attachment : Form_data.file option }

let message_form =
  Api_codec.Request.form
    ~schema:(`Assoc [ ("type", `String "object") ])
    ~decode:(fun (form : Form_data.t) ->
      match List.assoc_opt "message[body]" form.fields with
      | None -> Error "message[body] is required"
      | Some body ->
          Ok
            {
              body;
              attachment =
                List.find_opt
                  (fun (file : Form_data.file) -> file.filename <> "")
                  form.files;
            })
    ~encode:(fun message ->
      {
        Form_data.fields = [ ("message[body]", message.body) ];
        files = Option.to_list message.attachment;
      })
    ~validate:Validation.valid

let create_message =
  Endpoint.implement ~auth:signed_in
    (Spec.post ~max_body_bytes:(10 * 1024 * 1024) ~security:session.required
       ~operation_id:"createMessage" ~body:message_form
       ~response:(Response.http ~media_types:[ "text/html" ] ())
       Route.(root / "rooms" / "messages"))
    (fun _user message ->
      App_effect.return
        (if String.equal message.body "" then
           Http.html ~status:Error_policy.unprocessable_entity "<form>...</form>"
         else Http.redirect ~status:`See_Other "/rooms"))
```

## Schema derivation

`[@@deriving openapi_schema]` derives a schema for a record or for a variant.
A variant whose constructors are all nullary becomes a string `enum`. A variant
with payloads becomes a `oneOf` of tagged arrays that matches the
`ppx_deriving_yojson` encoding, `["Constructor", arg, ...]`, with an inline
record argument rendered as an object. Rename a constructor with
`[@openapi.name "..."]`. `[@openapi.format "..."]` and `[@openapi.description "..."]`
annotate a field, and `[@check "..."]` constrains it with an
[ArkType](https://arktype.io) definition: `[@check "1 <= string <= 10"]`
(`minLength`/`maxLength`), `[@check "0 < number <= 100"]`
(`exclusiveMinimum`/`maximum`), `[@check "string[] <= 5"]` (`maxItems`),
`[@check "string.email"]` or `[@check {|/^[a-z]+$/|}]` (`pattern`),
`[@check "number % 5"]` (`multipleOf`), and `[@check "'a' | 'b'"]` (`enum`), with `&`
intersecting terms. See the [`[@check]` reference](../docs/product/check-syntax.md). Constraints on an
`option` field are applied to the concrete branch of its `anyOf`.

`[@openapi.brand "ProjectId"]` names a field's scalar as a shared, branded
component, so an application declares `ProjectId`, `UserId`, and its other
identifiers this way in its DTOs. The brand follows an `option` into its concrete
branch and a list into its items, so `parent_id : int option` and `owners : int list` brand
the id rather than the container. The component is named by kind, so a client can
tell a `ProjectId` from a `UserId`. The endpoint-parameter helper
`Scalar_codec.brand ~component` does the same for path and query parameters.

## Settings

`Server_settings` is a plain record: start from `Server_settings.default` and
change fields with `{ Server_settings.default with port = 9000 }`. The core `Orest_web` library does not depend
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

`Orest_web_testing.Http_harness` runs requests through any `Http.handler` with
`Http.test`, without a socket, and returns a plain `reply`; `Http_harness.transport`
runs a typed client's exchanges the same way. The framework's own tests live in
`test/` next to this file and depend on nothing from any application; they are
the reference for how each guarantee above is exercised.

`Orest_web_testing.Http_assert` adds status, exact JSON, case-insensitive header,
and field-validation assertions. Failures include the response body. See the
[usage guide](../docs/product/http-test-assertions.md) for examples and
comparison semantics.

`Orest_web_testing.Openapi_assert` validates a generated OpenAPI document
structurally: every `$ref` resolves, operation ids are unique, each operation
documents a success response, path parameters match their template, security
schemes are defined, and every request body media type carries a schema. `make check` runs it
against the full application contract from `test/openapi_contract_test.ml`, and
the framework validates its own generated documents in `test/openapi_test.ml`.

`Json_schema` validates a JSON value against the subset of JSON Schema the
schema derivation emits, and `Orest_web_testing.Conformance` applies it to the
contract: `Conformance.send` runs a request through the HTTP harness and
validates the response body against the matched operation's documented schema,
and `Conformance.check_request` does the same for a request body. An application
test that goes through the harness therefore fails when a handler's response
drifts from the contract, not a generated client; an application's test helper can wrap
`Conformance.send` for exactly that reason. See
[the executable contract](../docs/product/executable-contract.md).

## Contract tools

`Orest_web_tools.Cli` is one command line over an API's operation list, so an
application gets its contract tooling from a single executable. `contracts` is the
function that returns the application's operations, such as `Spec.contracts` over its
specs:

```ocaml
let main ~contracts = exit (Orest_web_tools.Cli.run ~title:"My API" ~contracts ())
```

| Command | Does |
| --- | --- |
| `openapi [--output FILE] [--server-url URL]` | Exports the OpenAPI document. |
| `mock [--interface HOST] [--port PORT]` | Serves the contract with `Contract_mock`, without a database. |
| `contract [--baseline FILE] [--update]` | Compares the contract with a committed snapshot and fails on a breaking change. |
| `check [--dir DIR]`, `update [--dir DIR]` | Check, or rewrite, every committed contract file under `DIR` (default `contract`) in one run: the baseline and the three indices. `check` also runs `conventions` and reports every failure. |
| `routes`, `schemas`, `errors` | Print the endpoint, component-schema, and error-code indices. Each takes `--check FILE` to fail when a committed copy is stale, `--update FILE` to rewrite it, and `--output FILE`; `routes` and `schemas` take `--source` to link each row to its declaration. |
| `conventions` | Checks operation ids, tags, summaries, and module placement. |

None of the commands calls a service, so none needs a database. The exit status is `0`
on success, `1` when a check fails, and `2` for a usage error. `~module_layers`,
`~source_root`, and `~regenerate` adapt the source-level checks and messages to the
application's tree, and `~commands` adds the application's own commands to the same
command line; see `tools/cli.mli`. `Command` and `Golden` are the dispatcher and the
print/check/update behaviour, for a repository's own tools.

## Dependencies

`app_kernel` (`App_error`, `App_effect`), `validation_support`, `openapi` (the
contract, schema, validator, and OpenAPI document modules), `ptime`, Lwt, Logs, and
Yojson; the core links no HTTP server.
Nothing from any application's domain, ports, or persistence, and nothing from
`env_config`: environment parsing lives in the optional `orest_web_env` library,
and serving lives in `orest_web_runtime`. The reusable libraries are packaged
together as `orest-web` (`orest-web.runtime` is the serving half and `orest-web.tools`
the contract command line); run
`dune build -p orest-web` to build only them.

## Using orest-web from another project

The three framework packages — `orest-web`, `orest-web-client-unix`, and
`orest-web-otel` — install from a checkout of this repository with opam pins:

```sh
opam pin add -y orest-web.0.1.0 /path/to/orest --kind=path
opam pin add -y orest-web-client-unix.0.1.0 /path/to/orest --kind=path
opam pin add -y orest-web-otel.0.1.0 /path/to/orest --kind=path
```

A path pin installs the working tree as it is, so after a framework change run
`opam upgrade orest-web` (or `opam reinstall orest-web`) to rebuild the installed copy.
The consuming project then names the public libraries in its dune files
(`orest-web`, `orest-web.runtime`, `orest-web.testing`, …) and the ppx as
`orest-web.ppx_openapi_schema`. `make package-check` builds and tests the packages in
release mode, as opam does, so a dependency missing from an `.opam` file fails there.

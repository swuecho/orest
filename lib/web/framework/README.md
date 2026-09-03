# orest_web

A small, typed HTTP framework over [Dream](https://aantron.github.io/dream/)
for JSON APIs. It owns everything an API needs that is not business logic:
typed routes and parameters, request decoding, authentication policies,
endpoint compilation with an exception boundary, a shared error policy with a
derived OpenAPI catalogue, the OpenAPI document and documentation page, the
standard middleware stack, the listening socket, drained shutdown, and health
probes.

The library is wrapped: every module lives under `Orest_web`. Applications
typically add `-open Orest_web` to the dune flags of the libraries that build
endpoints.

## What an API writes

A feature module builds a list of endpoints from typed pieces:

```ocaml
open Orest_web

let id = Route.param ~name:"id" Parameter.Codec.int64

let item_codec =
  Api_codec.Response.make ~schema:Item_dto.item_openapi_schema
    ~encode:Item_dto.to_yojson

let endpoints ~(service : Item_service.t) =
  [
    Endpoint.Json.get
      Route.(root / "items" /: id)
      (fun id _context -> service.get id)
      ~auth:Authentication.public ~request:Endpoint.no_request
      ~summary:"Get an item" ~operation_id:"getItem"
      ~response:(Endpoint.json_response ~description:"Item" item_codec);
  ]
```

The composition root hands the endpoints to `Server`:

```ocaml
Server.run ~title:"Items API" settings endpoints
```

`Server.run` builds the standard stack, listens on the configured interface
and port, and drains in-flight requests on `SIGINT` or `SIGTERM`. Tests use
`Server.handler` with the same arguments and drive it in-process through
`Orest_web_testing.Http_harness`.

## Modules

| Module | Owns |
| --- | --- |
| `Route` | Typed route patterns. `Route.(root / "items" /: id)` has a type that lists its path parameters as leading handler arguments; the Dream pattern, the OpenAPI parameters, and the decoder come from that one value. Rejects malformed segments and repeated parameter names. |
| `Parameter` | Query and header parameters with their codec and OpenAPI metadata. `Parameter.Codec` holds primitive codecs and `refine` for opaque domain types. |
| `Request_decoder` | Applicative composition of parameters into one request value. Independent decoders combined with `and+` are all evaluated, and their errors are reported together. |
| `Api_codec` | Request codecs (decode plus validate plus schema) and response codecs (encode plus schema), with `Response.list` and `Response.wrap` for arrays and single-key envelopes. |
| `Authentication` | `public`, `optional`, and `required` policies for an `Authorization` scheme. A policy's type is the context the handler receives; its security is derived into the contract and the OpenAPI security scheme. `Authentication.scheme` bundles the two authenticating policies for one scheme. |
| `Handler_context` | The `auth`, `params`, and `body` a handler receives. |
| `Endpoint` | Compiles method, authentication, route, request decoder, body codec, response codec, and error policy into one `Endpoint.t` carrying a Dream handler and an `Api_contract.operation`. `Json.get`, `Json.post`, `Json.put`, `Json.patch`, `Json.delete`, `Json.post_result`, and `No_content.delete` are the only builders. |
| `Error_policy` | The HTTP status of every application and request error, the catalogue derived from the same match, and the default error rendering and logging. |
| `Request_id` | `X-Request-Id` correlation. |
| `Request_body` | The JSON body limit middleware and bounded body decoding. |
| `Server` | `settings` (an `Env_config` specification), `handler` (the standard stack), `serve`, and `run`. |
| `Server_shutdown` | Tracks in-flight requests so shutdown can wait for them. |
| `Health` | `GET /health/live` and `GET /health/ready` over a readiness check. |
| `Api_docs` | `GET /openapi.json` and `GET /docs`. |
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
- **Statuses are a framework decision.** `Error_policy` maps each error to a
  status once; the documented error responses are derived from the same match,
  so the OpenAPI catalogue cannot drift. Public endpoints do not document 401
  or 403, and request errors are documented only where a body is read.
- **Construction fails fast.** Duplicate routes, duplicate operation ids,
  duplicate parameters, repeated route parameter names, and conflicting
  security scheme definitions raise `Invalid_argument` when the endpoint list
  is assembled, not on the first request.

## Error policy

The default policy answers `{"error": message}` and, for validation failures,
adds `"details": [{"field", "message"}, ...]`. Its schema is registered as the
`ErrorMessage` component. An API with its own error format supplies a policy
once and passes it to every builder:

```ocaml
let policy =
  Endpoint.policy
    ~error_responses:(Endpoint.error_responses ~schema:My_error_dto.schema ())
    ~request_error_responses:(Endpoint.request_error_responses ~schema:My_error_dto.schema ())
    ~respond_error:My_http.respond_error
    ~respond_request_error:My_http.respond_request_error ()
```

`Error_policy.error_responder` and `request_error_responder` build responders
from a body function, keeping the shared statuses and logging. An API that
must change a status, as RealWorld does for malformed JSON, passes its own
status function to both the responder and `request_error_responses` so the
document matches what is sent.

## Settings

`Server.settings` reads `INTERFACE`, `PORT`, `CORS_ALLOW_ORIGIN`,
`MAX_JSON_BODY_BYTES`, and `SHUTDOWN_TIMEOUT_SECONDS`, with defaults. An
application embeds it in its own `Env_config` specification.

## Testing

`Orest_web_testing.Http_harness` runs requests through any Dream handler with
`Dream.test` and returns a plain `reply`. The framework's own tests live in
`test/` next to this file and depend on nothing from any application; they are
the reference for how each guarantee above is exercised.

## Dependencies

`app_kernel` (`App_error`, `App_effect`), `env_config`, `validation_support`,
`api_contract`, `openapi_document`, `openapi_schema_runtime`, Dream, Lwt, and
Yojson. Nothing from any application's domain, ports, or persistence.

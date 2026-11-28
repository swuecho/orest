# Glossary

The vocabulary the framework code, contracts, and tests share.

## Framework (`orest_web`)

- **Endpoint** — one operation: a typed route, a handler, request inputs, a success
  response, and documentation metadata. Built with the endpoint DSL; see
  [`orest-web/README.md`](../../orest-web/README.md).
- **Spec** — the transport-neutral description of an endpoint (route, inputs, response,
  OpenAPI metadata), shared by the server, OpenAPI generator, and typed OCaml client.
- **Route** — a typed path pattern whose parameter names become the leading handler
  arguments (`Route.(root / "items" /: id)`). `Route.scope` prepends a shared prefix.
- **Handler inputs** — the authentication context, the decoded body, and the decoded
  query/header parameters, delivered to a handler as curried arguments after the route's
  path parameters.
- **Policy** — how a surface documents and renders errors (`Error_policy.t`), including an
  optional application-error `registry`.
- **Codec** — a typed value that pairs JSON conversion with an OpenAPI schema.
  `Api_codec.Request` decodes a body and validates it into a domain value;
  `Api_codec.Response` encodes a domain value. See
  [JSON error policies and codec helpers](error-policies-and-codecs.md).
- **Contract** — the client-visible description of every operation (`Api_contract`). The
  endpoint DSL is the source; OpenAPI, generated TypeScript clients, and route/schema
  indices are derived, and the OCaml client calls the specs directly.
- **Operation** — one contract entry, identified by a stable lowerCamelCase
  `operation_id`.
- **Component** — a named JSON Schema shared by operations, such as a DTO or a branded id.
- **Error code** — a stable, machine-readable string in the default error body, derived
  from the error constructor. See
  [Structured application error model](structured-error-model.md).

## Operations

- **Runtime** — the serving half of the framework (`orest_web_runtime`): the middleware
  stack, socket, CORS, rate limiting, telemetry, and shutdown.
- **Liveness / readiness** — the two probes: liveness answers as long as the process is
  up; readiness checks its dependencies.
- **Deadline** — a per-request time budget that fails a slow handler with a timeout
  before the client gives up.
- **Request id** — a correlation id attached to a request and included in error logs.

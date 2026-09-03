# Endpoint combinator pattern

## Summary

The endpoint combinator pattern represents an HTTP handler as a sequence of
small processing stages:

```text
request
  -> authenticate
  -> decode
  -> validate
  -> execute application service
  -> encode response
```

Each stage either passes a typed value and the request to the next stage or
immediately returns an HTTP error. Controllers therefore describe the success
path while shared combinators handle repetitive branching.

## Core idea

A combinator accepts a continuation representing the remainder of the
request pipeline. A simplified decoder looks like this:

```ocaml
let decode decoder next request =
  let* decoded = Http.decode_body decoder request in
  match decoded with
  | Ok body -> next body request
  | Error error -> respond_error request error
```

On success it calls:

```ocaml
next body request
```

On failure it returns a response without calling `next`. This is the
short-circuiting behavior of the pattern.

## Endpoint shape

The current endpoint layer uses typed descriptors rather than
continuation-style handler combinators. A JSON body descriptor couples the
wire decoder, validation conversion, and generated schema:

```ocaml
type ('raw, 'validated) json_body =
  { decode : Yojson.Safe.t -> ('raw, string) result;
    validate : 'raw -> 'validated Validation.t;
    body_schema : Yojson.Safe.t }
```

`Endpoint.Json.post` performs bounded body reading, decoding, validation,
service-result handling, and response encoding. `Realworld_http` contains the
small path/query conversion helpers needed inside RealWorld controllers.

## Example

```ocaml
let create_body =
  Endpoint.validated_json_body
    ~schema:Realworld_comment_dto.create_request_openapi_schema
    ~validate:Realworld_comment_dto.validate_create
    Realworld_comment_dto.create_request_of_yojson
```

This reads as:

1. Require an authenticated user.
2. Decode the request body.
3. Validate the comment and construct a private command.
4. Call the application service.
5. Encode either the created comment or the application error.

The `@@` operator is only low-precedence function application. It lets each
continuation be written without deeply nested parentheses.

## Layer responsibilities

The pattern preserves the project's architectural boundaries:

| Layer | Responsibility |
|---|---|
| Endpoint combinator | Generic HTTP control flow and short-circuiting |
| Controller | Route-specific composition and parameter selection |
| DTO | JSON structure and primitive decoding |
| Validation | Pure normalization and input constraints |
| Service | Authorization, orchestration, and business operations |
| Repository | Persistence and transaction boundaries |

Combinators should not contain route-specific business rules. Validation
should not perform database access, and controllers should not implement
repository logic.

## Adding a new endpoint

Use only the stages needed by the route:

```ocaml
let handler =
  Endpoint.required_user service
  @@ fun user ->
  Endpoint.decode request_decoder
  @@ fun dto ->
  Endpoint.validate (validate dto)
  @@ fun command request ->
  Endpoint.respond request response_encoder
    (service.operation ~user_id:user.id command)
```

For a read-only public endpoint, authentication, decoding, and validation may
all be unnecessary:

```ocaml
let tags request =
  Endpoint.respond request Realworld_tag_dto.response (service.list ())
```

Do not add a combinator for behavior used by only one simple endpoint. Extract
one when it represents repeated control flow or enforces a cross-cutting rule.

## Runtime guarantees

Every endpoint constructed through `Endpoint`, including `Endpoint.Raw`, is
wrapped in an exception boundary. An exception that escapes a handler, whether
raised synchronously or as a rejected Lwt promise, is converted into an
`App_error.Infrastructure_failure` with component `handler`, the endpoint's
`operation_id` as the operation label, and the exception text as the private
diagnostic. The endpoint's error responder then logs it and renders it in the
same format as any other infrastructure failure, so clients never see Dream's
default error page. Lwt cancellation is propagated unchanged.

Typed builders take a `Route.t` such as
`Route.(root / "api" / "articles" /: Realworld_endpoint.slug)`. The route's type
lists its path parameters as leading arguments of the handler, and the Dream
pattern, the OpenAPI parameters, and the parameter decoder are all derived from
that one value, so a route and its parameters cannot disagree by construction.

The documented error responses follow the endpoint's shape. A policy's
`error_responses` is a catalogue; the compiler drops 401 and 403 for public
endpoints, which never authenticate and have no principal to refuse, and adds
the 413 and 415 request errors only when the endpoint reads a JSON body.

Assembling an endpoint list into routes or contracts rejects two endpoints
that share a method and path, or that share an `operation_id`. Either would
otherwise fail silently, as a shadowed route or a corrupt OpenAPI document.

`Raw` endpoints keep a path string. For them, construction checks that the
declared `Path` parameters match the `:name` segments exactly and raises
`Invalid_argument` naming the operation, so a typo fails at startup rather than
from `Dream.param` on the first request.

## Benefits

- The successful request path is visible from top to bottom.
- Authentication and validation requirements are explicit.
- Error responses are consistent across endpoints.
- DTOs, validated commands, and service results remain statically typed.
- Common behavior has one implementation and can be tested independently.
- Adding a processing stage does not require another level of manual result
  matching in every controller.

## Tradeoffs

- Continuation passing and partial application may be unfamiliar initially.
- Type errors can mention higher-order function types when stages are composed
  incorrectly.
- Excessive combinators can turn straightforward handlers into a private web
  framework.
- The request is passed explicitly because later stages may need route
  parameters, headers, logging context, or response metadata.

Keep the combinator set small and infrastructure-focused. If a pipeline begins
to require complex branching, write that portion directly in the controller or
move the underlying decision into the application service.

## Related documentation

See [realworld-endpoint-pipeline.md](realworld-endpoint-pipeline.md) for a
step-by-step expansion of the login handler and a detailed explanation of how
Dream supplies its request argument.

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

## Combinator shape

Most combinators follow this conceptual type:

```ocaml
type 'value next =
  'value -> Dream.request -> Dream.response Lwt.t

type 'value stage =
  'value next -> Dream.request -> Dream.response Lwt.t
```

The project provides the following stages in `Realworld_endpoint`:

```ocaml
required_user  (* authenticate and pass Realworld.user *)
optional_user  (* pass Realworld.user option *)
decode         (* decode JSON and pass a typed DTO *)
validate       (* validate input and pass a private command *)
int64_param    (* parse and pass an int64 path parameter *)
respond        (* encode a service result *)
no_content     (* return 204 for a successful unit result *)
```

## Example

```ocaml
let create_comment =
  Endpoint.required_user service
  @@ fun user ->
  Endpoint.decode Realworld_comment_dto.create_request_of_yojson
  @@ fun body ->
  Endpoint.validate
    (Realworld_comment_validation.create body.comment.body)
  @@ fun comment request ->
  Endpoint.respond request ~status:`Created
    Realworld_comment_dto.response
    (service.create_comment ~user_id:user.id
       ~slug:(Dream.param request "slug") comment)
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

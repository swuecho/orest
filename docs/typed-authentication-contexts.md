# Typed authentication contexts

This project uses typed authentication policies to connect three facts that
would otherwise be maintained separately:

1. how a request token is handled;
2. what authentication context a handler receives;
3. which security requirement appears in the endpoint's OpenAPI contract.

The pattern makes it impossible for a migrated endpoint to advertise required
authentication while invoking its handler with an optional user, or to invoke
a required handler before authentication has succeeded.

All RealWorld routes use typed policies. The general untyped endpoint builders
remain useful for framework-level and Todo endpoints that do not participate
in RealWorld authentication.

## The problem

Previously, a protected handler performed authentication itself:

```ocaml
let create command request =
  let open Lwt_result.Syntax in
  let* user = Realworld_http.required_user authenticate request in
  service.create ~author_id:user.id command
```

Its endpoint independently declared security metadata:

```ocaml
Endpoint.post_json "/api/articles" create
  ~security:Endpoint.Required_token
  ...
```

Nothing in the type system connected those expressions. A route could say
`Required_token` in OpenAPI but call `optional_user`, omit authentication, or
perform it inconsistently. Every handler also repeated token plumbing.

## The core types

`Realworld_auth` defines the authentication function used by the application:

```ocaml
type authenticate =
  string -> (Realworld.user, App_error.t) result Lwt.t
```

It also exposes two abstract types:

```ocaml
type authenticated
type 'context policy
```

`authenticated` is evidence that the request contained a token accepted by
the configured authentication function. Its representation is private to the
module, so controllers cannot manufacture this evidence.

`'context policy` is parameterized by the exact value delivered to a handler.
The three policy constructors have different context types:

```ocaml
val public : unit policy
val optional : authenticate -> authenticated option policy
val required : authenticate -> authenticated policy
```

The mapping is therefore:

| Policy | Missing token | Invalid token | Handler context |
| --- | --- | --- | --- |
| `public` | Allowed | Not inspected | `unit` |
| `optional authenticate` | Allowed | Authentication error | `authenticated option` |
| `required authenticate` | `Missing_token` | Authentication error | `authenticated` |

Optional authentication does not silently ignore an invalid supplied token.
Absence produces `None`, but a present invalid token remains an error.

## Why the context is abstract

Internally, a successful context stores both the authenticated user and the
original encoded token:

```ocaml
type authenticated = {
  user : Realworld.user;
  encoded_token : string;
}
```

Consumers can only read it through accessors:

```ocaml
val user : authenticated -> Realworld.user
val user_id : authenticated -> User_id.t
val encoded_token : authenticated -> string
val optional_user_id : authenticated option -> User_id.t option
```

This has two benefits. First, a value of type `authenticated` can only come
from successful policy resolution. Second, required routes can access the
original token without rereading the header or using a fallback value.

For example, the current-user route now returns its token safely:

```ocaml
let current authenticated _request =
  Lwt_result.return
    ( Realworld_auth.user authenticated,
      Realworld_auth.encoded_token authenticated )
```

There is no `string option` and no empty-string fallback because the context
proves that a token was present.

## Policies carry behavior and documentation

The concrete policy is a typed record:

```ocaml
type 'context policy = {
  security : Api_contract.security;
  resolve :
    Dream.request -> ('context, App_error.t) result Lwt.t;
}
```

Its phantom-like type parameter connects its resolver to the handler context.
The record is abstract outside `Realworld_auth`, so only the module's smart
constructors can pair a resolver with security metadata.

The endpoint layer uses two operations:

```ocaml
val security : 'context policy -> Api_contract.security

val resolve :
  'context policy ->
  Dream.request ->
  ('context, App_error.t) result Lwt.t
```

Because both values come from one policy, runtime authentication and OpenAPI
security cannot drift apart on a typed endpoint.

## Typed endpoint builders

The pilot adds typed alternatives alongside the existing builders:

```ocaml
Endpoint.get_json_with_auth
Endpoint.post_json_with_auth
```

Conceptually, the GET builder accepts:

```ocaml
auth:'context Realworld_auth.policy ->
('context -> Dream.request -> ('response, App_error.t) result Lwt.t) ->
Endpoint.t
```

The same `'context` appears in the policy and handler. Passing a required
policy therefore forces the first handler argument to be an `authenticated`
value. Passing an optional policy forces it to be `authenticated option`.

The builder derives the endpoint contract automatically:

```ocaml
~security:(Realworld_auth.security auth)
```

Call sites no longer provide a separate `~security` argument.

## Request flow without a JSON body

For a typed GET endpoint, processing is:

```text
HTTP request
  -> resolve authentication policy
  -> authentication error response, or typed context
  -> invoke handler with typed context and request
  -> encode success or application error
```

A required feed handler is consequently concise:

```ocaml
let feed authenticated request =
  let open Lwt_result.Syntax in
  let* limit, offset = Realworld_http.validation (pagination request) in
  service.feed
    ~viewer_id:(Realworld_auth.user_id authenticated)
    ~limit ~offset
```

And its endpoint declaration provides the proof:

```ocaml
Endpoint.get_json_with_auth "/api/articles/feed" feed
  ~auth:(Realworld_auth.required authenticate)
  ...
```

The handler cannot observe `None`; that state is excluded by its type.

## Request flow with a JSON body

The typed POST and PUT builders authenticate before reading or validating the
request body:

```text
HTTP request
  -> resolve authentication policy
  -> decode JSON body
  -> validate decoded input
  -> invoke handler with typed context, validated input, and request
  -> encode response
```

For required routes, a missing or invalid token is therefore reported before a
malformed or invalid body. Unauthorized requests are rejected without reading
and parsing their payload. Public policies resolve immediately to `unit`, so
public login and registration routes proceed directly to body decoding.

The resulting handler shape is:

```ocaml
let create authenticated command _request =
  service.create
    ~author_id:(Realworld_auth.user_id authenticated)
    command
```

The handler only contains route-specific work. Body decoding, validation,
authentication, and error rendering remain in the endpoint layer.

## Optional authentication

An optional route receives an already-resolved context:

```ocaml
let list viewer request =
  let open Lwt_result.Syntax in
  let* limit, offset = Realworld_http.validation (pagination request) in
  service.list
    ~viewer_id:(Realworld_auth.optional_user_id viewer)
    { ... }
```

The route declaration determines the context type:

```ocaml
Endpoint.get_json_with_auth "/api/articles" list
  ~auth:(Realworld_auth.optional authenticate)
  ...
```

The controller no longer parses the header or calls the user service. It only
decides how an optional authenticated identity affects the use case.

## Public endpoints

Public handlers receive `unit`:

```ocaml
let list () _request = service.list ()

Endpoint.get_json_with_auth "/api/tags" list
  ~auth:Realworld_auth.public
  ...
```

Using the public policy still matters even though its runtime context is
`unit`: it makes the lack of authentication explicit and derives
`No_security` for the API contract through the same mechanism as protected
routes.

## Error behavior

Typed policies reuse the existing `App_error.t` model:

- a required request without a token returns `App_error.Missing_token`;
- a rejected token returns the authentication service's error, normally
  `App_error.Unauthorized`;
- an optional request without a token succeeds with `None`;
- an optional request with an invalid token fails rather than becoming
  anonymous.

`Endpoint` forwards these errors to the route's configured error renderer, so
the RealWorld HTTP representation remains unchanged:

- missing token: `errors.token = ["is missing"]`;
- invalid token: `errors.token = ["is invalid or missing"]`.

## Separation from untyped endpoints

The manual `Realworld_http.optional_user` and `required_user` helpers were
removed after the migration. Authentication now enters RealWorld controllers
only through a typed endpoint policy.

The original endpoint builders remain available for unrelated routes that do
not need a RealWorld authentication context, including health, API
documentation, and Todo endpoints. The important boundary is that every
RealWorld controller uses a `*_with_auth` builder, even for public operations.
This keeps its security contract explicit and prevents future routes from
reintroducing manual token handling.

## Adding or migrating a route

For a route without a JSON body:

1. add a context argument before the Dream request argument;
2. replace manual `required_user` or `optional_user` calls with context
   accessors;
3. use `Endpoint.get_json_with_auth`;
4. pass exactly one of `public`, `optional authenticate`, or
   `required authenticate`;
5. remove the separate `~security` argument.

For a route with a JSON body, the handler arguments are:

```ocaml
context -> validated_body -> Dream.request -> result
```

Use `Endpoint.post_json_with_auth` and follow the same policy selection rules.
Future typed PUT, PATCH, and DELETE builders should preserve the corresponding
legacy builder's decoding and error-ordering behavior.

## Testing the pattern

Tests should cover both the policy and endpoint integration:

- public resolution;
- optional missing, valid, and invalid tokens;
- required missing, valid, and invalid tokens;
- authenticated user and encoded-token accessors;
- security metadata derived from the selected policy;
- body decoding and authentication precedence;
- unchanged HTTP error payloads.

The important test is not only that authentication succeeds. It is that the
same policy simultaneously produces the intended handler type, runtime
behavior, and API contract.

## Current coverage

Every RealWorld user, tag, article, comment, and profile route now selects one
of the three typed policies. The endpoint layer provides authenticated
variants for:

- JSON GET responses;
- JSON POST requests and responses;
- POST operations without a request body;
- JSON PUT requests and responses;
- JSON DELETE responses;
- DELETE operations returning no content.

Together these builders cover public, optional, and required authentication
for both bodyless and validated-JSON request flows. New RealWorld routes should
use the matching `*_with_auth` builder rather than adding manual header or
authentication logic to a controller.

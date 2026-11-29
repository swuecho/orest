# Typed authentication contexts

orest-web uses typed authentication policies to connect three facts that
would otherwise be maintained separately:

1. how a request token is handled;
2. what authentication context a handler receives;
3. which security requirement appears in the endpoint's OpenAPI contract.

The pattern makes it impossible for a migrated endpoint to advertise required
authentication while invoking its handler with an optional user, or to invoke
a required handler before authentication has succeeded.

Every route uses typed policies. Public endpoints such as health declare
`Authentication.public`; an application builds its bearer scheme once with
`Authentication.bearer` and hands the resulting `auth.optional` and
`auth.required` policies to every endpoint that needs them. The
[PostgreSQL starter](../../starter/src/notes.ml) builds one `writer` policy this way
for its create, update, and delete endpoints.

## The problem

Previously, a protected handler performed authentication itself:

```ocaml
let create command request =
  let open Lwt_result.Syntax in
  let* user = authenticate_request request in
  service.create ~author_id:user.id command
```

Its endpoint independently declared security metadata:

```ocaml
Endpoint.post "/api/projects" create
  ~security:Endpoint.Required_token
  ...
```

Nothing in the type system connected those expressions. A route could say
`Required_token` in OpenAPI but call `optional_user`, omit authentication, or
perform it inconsistently. Every handler also repeated token plumbing.

## The core types

The framework-level `Authentication` module defines authentication generically
over the principal returned by the application:

```ocaml
type 'principal authenticate =
  string -> ('principal, App_error.t) result Lwt.t
```

It also exposes two abstract types:

```ocaml
type 'principal authenticated
type 'context policy
```

`authenticated` is evidence that the request contained a token accepted by
the configured authentication function. Its representation is private to the
module, so controllers cannot manufacture this evidence.

`'context policy` is parameterized by the exact value delivered to a handler.
The three policy constructors have different context types:

```ocaml
val public : unit policy
val optional :
  scheme:string ->
  'principal authenticate ->
  'principal authenticated option policy

val required :
  scheme:string ->
  'principal authenticate ->
  'principal authenticated policy
```

An application builds one `Authentication.bearer` scheme for its principal type
(an `Account.t`, say), so every endpoint receives the same `auth.optional` and
`auth.required` policies.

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
type 'principal authenticated = {
  principal : 'principal;
  encoded_token : string;
}
```

Consumers can only read it through accessors:

```ocaml
val user : authenticated -> Account.t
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
    ( Authentication.principal authenticated,
      Authentication.encoded_token authenticated )
```

There is no `string option` and no empty-string fallback because the context
proves that a token was present.

## Policies carry behavior and documentation

The concrete policy is a typed record:

```ocaml
type 'context policy = {
  security : Api_contract.security;
  resolve :
    Http.request -> ('context, App_error.t) result Lwt.t;
}
```

Its phantom-like type parameter connects its resolver to the handler context.
The record is abstract outside `Authentication`, so only the module's smart
constructors can pair a resolver with security metadata.

The endpoint layer uses two operations:

```ocaml
val security : 'context policy -> Api_contract.security

val resolve :
  'context policy ->
  Http.request ->
  ('context, App_error.t) result Lwt.t
```

Because both values come from one policy, runtime authentication and OpenAPI
security cannot drift apart on a typed endpoint.

## Specs and implementations

An endpoint's spec documents who may call it; `Endpoint.implement` takes the
policy that enforces it:

```ocaml
val implement :
  ('fn, 'context -> 'b -> 'out App_effect.t, 'bw, 'b, 'out, 'ow) Spec.t ->
  auth:'context Authentication.policy ->
  'fn ->
  Endpoint.t
```

The same `'context` appears in the policy and the handler. Passing a required
policy therefore forces the handler's context argument to be an `authenticated`
value. Passing an optional policy forces it to be `authenticated option`.

The spec's `~security` is the documented half of the policy, built with
`Authentication.Security` so that it needs no `authenticate` function:

```ocaml
Spec.get ~security:(Authentication.Security.bearer ()).required ...
```

A policy built by `Authentication.bearer` documents exactly that security, and
`implement` raises `Invalid_argument` when the two disagree. The contract a spec
produces and the authentication a server runs therefore cannot drift apart.

## Request flow without a JSON body

For a typed GET endpoint, processing is:

```text
HTTP request
  -> resolve authentication policy
  -> authentication error response, or typed context
  -> decode the route's path parameters and query inputs
  -> invoke handler with the route's inputs and the typed context
  -> encode success or application error
```

A required handler is consequently concise:

```ocaml
let list (limit, offset) authenticated =
  service.list ~actor:(account_id authenticated) ~limit ~offset
```

And its endpoint declaration provides the proof:

```ocaml
Endpoint.implement ~auth:auth.required
  (Spec.get ~security:(Authentication.Security.bearer ()).required ...
     Route.(root / "api" / "projects" /? pagination_request))
  list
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
  -> invoke handler with the route's inputs, typed context, and validated input
  -> encode response
```

For required routes, a missing or invalid token is therefore reported before a
malformed or invalid body. Unauthorized requests are rejected without reading
and parsing their payload. Public policies resolve immediately to `unit`, so
public login and registration routes proceed directly to body decoding.

The resulting handler shape is:

```ocaml
let create authenticated command =
  service.create
    ~author_id:(account_id authenticated)
    command
```

The handler only contains route-specific work. Body decoding, validation,
authentication, and error rendering remain in the endpoint layer.

## Optional authentication

An optional route receives an already-resolved context:

```ocaml
let list params viewer =
  service.list ~viewer_id:(optional_account_id viewer) params
```

The route declaration determines the context type:

```ocaml
Endpoint.implement ~auth:auth.optional
  (Spec.get ~security:(Authentication.Security.bearer ()).optional ...
     Route.(root / "api" / "projects" /? list_request))
  list
```

The controller no longer parses the header or calls the user service. It only
decides how an optional authenticated identity affects the use case.

## Public endpoints

Public handlers receive `unit`:

```ocaml
let list () () = service.list ()

Endpoint.implement ~auth:Authentication.public
  (Spec.get ~security:Authentication.Security.public ... Route.(root / "api" / "tags"))
  list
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

`Endpoint` forwards these errors to the route's configured error renderer, so the
standard `{ "error": ..., "code": ... }` body is unchanged: a missing or invalid
token is rendered as `unauthorized`.

## Separation from untyped endpoints

Authentication enters controllers only through a typed endpoint policy; there is
no manual header parsing.

Health, account, workspace, and registry routes are all specs implemented with
`Endpoint.implement`, including public operations. This keeps the security contract explicit and
prevents future routes from reintroducing manual token handling.

## Adding or migrating a route

For a route without a JSON body:

1. take the context as the argument after the route's inputs;
2. replace manual `required_user` or `optional_user` calls with context
   accessors;
3. describe it with `Spec.get` and a typed `Route.t`, joining the route's
   `Request_decoder.t` with `/?` for query and header inputs;
4. document its security with `Authentication.Security`, and implement it with
   exactly one of `public`, `optional authenticate`, or `required authenticate`;
5. take `()` as the handler's last argument, since a `get` has no body.

For a route with a JSON body, the handler arguments are:

```ocaml
route_inputs... -> context -> validated_body -> result
```

Use `Spec.post` and follow the same policy selection rules.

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

Every account, workspace, and registry route selects one of the three typed
policies. The endpoint layer provides authenticated variants for:

- JSON GET responses;
- JSON POST requests and responses;
- POST operations without a request body;
- JSON PUT requests and responses;
- JSON DELETE responses;
- DELETE operations returning no content.

Together these cover public, optional, and required authentication for both
bodyless and validated-JSON request flows. New routes should use the matching spec
builder and response rather than adding manual header or authentication logic to a
controller.

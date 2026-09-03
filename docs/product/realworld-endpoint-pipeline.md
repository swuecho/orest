# RealWorld endpoint pipeline

> **Historical note.** This document explains the continuation-passing
> combinators (`Endpoint.decode`, `Endpoint.validate`, `Endpoint.respond`, and
> `@@`) that RealWorld controllers used before the typed builders. The current
> pipeline is assembled once by `Endpoint`'s compiler from a `Route.t`, an
> `Authentication` policy, a `Request_decoder`, an `Api_codec.Request`, and an
> `Api_codec.Response`; see the
> [type-indexed endpoint tutorial](type-indexed-endpoint-tutorial.md) and the
> [framework README](../../lib/web/framework/README.md). The explanation below
> is kept because the partial-application reasoning it teaches still applies to
> OCaml code in general. The step-by-step login implementations it refers to
> are no longer in the controller.

For a focused explanation of why `request` is absent from `fun body ->` and
then appears in a later continuation, see
[Why `request` seems to disappear](ocaml-hidden-request-parameter.md).

In the historical design the login handler was built from small combinators:

```ocaml
let login_body =
  Endpoint.validated_json_body
    ~schema:Realworld_user_dto.login_request_openapi_schema
    ~validate:Realworld_user_dto.validate_login
    Realworld_user_dto.login_request_of_yojson
```

Today the same three pieces are one request codec,
`Realworld_user_dto.login_codec`, passed as `~body` to `Endpoint.Json.post`.

## The `@@` operator

`@@` is OCaml's low-precedence function-application operator:

```ocaml
function_ @@ argument
```

is equivalent to:

```ocaml
function_ argument
```

Its low precedence makes it convenient when the argument is an anonymous
function. For example:

```ocaml
Endpoint.decode decoder
@@ fun body -> handle body
```

is equivalent to:

```ocaml
Endpoint.decode decoder (fun body -> handle body)
```

`@@` does not implement decoding, error handling, or function composition. It
only applies a function to an argument. The endpoint helpers implement the
control flow.

## Why `login` is a request handler

`Endpoint.decode` has the following general shape:

```ocaml
let decode decoder next request =
  let* decoded = Request_body.decode_body decoder request in
  match decoded with
  | Ok body -> next body request
  | Error error -> Realworld_http.respond_error request error
```

It accepts three arguments:

1. A JSON decoder.
2. A continuation to call after successful decoding.
3. The incoming Dream request.

The controller initially supplies only the first two arguments. This is
partial application:

```ocaml
Endpoint.decode decoder next
```

The result is another function waiting for a request:

```ocaml
fun request -> Endpoint.decode decoder next request
```

That returned function is assigned to `login` and registered with Dream:

```ocaml
Dream.post "/api/users/login" login
```

When a matching HTTP request arrives, Dream calls:

```ocaml
login request
```

## Where `request` in `fun credentials request ->` comes from

There is only one Dream request. The helpers pass that same value from one
function to the next. It is easier to see if the two continuation functions
are given names:

```ocaml
let after_validation credentials request =
  Endpoint.respond request encode (service.login credentials)

let after_decode body request =
  Endpoint.validate (credentials_from body) after_validation request

let login request =
  Endpoint.decode decoder after_decode request
```

The request moves through those functions like this:

```text
Dream gives request to login
login gives request to decode
decode gives request to after_decode
after_decode gives request to validate
validate gives request to after_validation
after_validation gives request to respond
```

The concise version hides the `request` parameter of `after_decode`:

```ocaml
let after_decode body =
  Endpoint.validate (credentials_from body) after_validation
```

It has not disappeared. The expression on the right returns a function that
is waiting for a request. Writing that returned function explicitly gives:

```ocaml
let after_decode body =
  fun request ->
    Endpoint.validate (credentials_from body) after_validation request
```

Now substitute `after_decode` into the important line inside `decode`:

```ocaml
after_decode body request
```

OCaml reads that as:

```ocaml
(after_decode body) request
```

First, `after_decode body` produces the function waiting for the request.
Second, `decode` applies `request` to that function. That is the exact point
where the apparently missing request is supplied.

The later `fun credentials request ->` is the next handoff. It is
`after_validation`, and `validate` calls it with:

```ocaml
after_validation credentials request
```

So the request never vanishes or gets recreated. The same value is handed to a
series of functions; the short syntax merely leaves some of those function
parameters unwritten. `@@` only supplies continuation functions and plays no
part in supplying the request.

## Fully expanded login handler

Without `@@` or hidden partial application, the handler is approximately:

```ocaml
let login credentials request =
  Endpoint.respond request Realworld_user_dto.response_with_token
    (service.login credentials)
```

The shorter version expresses the same nested callbacks without deeply nested
parentheses.

## Step-by-step transformation

The controller keeps six equivalent login implementations in learning order:

1. `_login_step_1_control_flow` contains the decoding, validation, service
   result matching, and error responses directly. There are no endpoint
   helpers hiding control flow.
2. `_login_step_2_helpers` replaces that repeated control flow with
   `Endpoint.decode`, `Endpoint.validate`, and `Endpoint.respond`. Every
   `request` parameter and application is still written explicitly.
3. `_login_step_3_return_validation_handler` names the function returned by
   `fun body ->`. Its `validation_handler request` parameter makes the request
   waiting point visible. `decode` calls that returned handler when it
   evaluates `next body request`.
4. `_login_step_4_partial_inner_request` inlines `validation_handler`, leaving
   a partially applied `Endpoint.validate` that is still waiting for the same
   request.
5. `_login_step_5_partial_outer_request` removes `request` from the outer login
   function too. The partially applied `Endpoint.decode` call is itself the
   Dream request handler.
6. `login` replaces the nested function-argument parentheses with `@@`. This
   changes only the syntax, not the control flow or the types.

The most important transition is step 2 to steps 3 and 4:

```ocaml
(* Step 2: request is visible. *)
fun body request ->
  Endpoint.validate validation next request

(* Step 3: the same request belongs to a returned function. *)
fun body ->
  let validation_handler request =
    Endpoint.validate validation next request
  in
  validation_handler

(* Step 4: partial application hides that returned function. *)
fun body ->
  Endpoint.validate validation next
```

The `request` in `fun credentials request ->` belongs to the next function in
the chain. The first hidden request is accepted by the validation handler;
that handler then passes the same value to the validation-success continuation.

The expression in step 4 still returns `fun request -> ...`, so all three forms
are equivalent. Read the stages in order in
`lib/web/realworld/realworld_user_controller.ml`, comparing only one step at a time.

## Request flow

Given this body:

```json
{
  "user": {
    "email": "alice@example.com",
    "password": "password123"
  }
}
```

the request flows through the handler as follows:

```text
Dream calls login request
  -> decode reads and parses the body
  -> decode calls next body request
  -> validate checks and constructs private credentials
  -> validate calls next credentials request
  -> service.login credentials performs the application operation
  -> respond converts the service result into an HTTP response
```

The endpoint helpers explicitly pass the same `request` value to the next
successful continuation. They retain it because response generation and error
logging may need request context.

If decoding or validation fails, the corresponding helper returns an error
response instead of invoking the next continuation. This gives the pipeline
its short-circuiting behavior.

## Reading the concise form

The original handler can be read from top to bottom as:

```text
Decode the login JSON.
If successful, receive body.
Validate credentials from body.
If successful, receive credentials and request.
Call the login service and encode its result.
```

The current implementation expresses this flow through an `Api_codec.Request`
codec passed to `Endpoint.Json.post`. The compiler performs the same decode,
validate, execute, and encode steps in the same order, so this reading still
describes what happens; only the combinators are no longer written by hand.

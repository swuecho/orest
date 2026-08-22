# RealWorld endpoint pipeline

The RealWorld controller uses small endpoint combinators to handle decoding,
validation, authentication, and response encoding. For example, the login
handler is defined as:

```ocaml
let login =
  Endpoint.decode Realworld_user_dto.login_request_of_yojson
  @@ fun body ->
  Endpoint.validate
    (Realworld_user_validation.credentials
       ~email:body.user.email ~password:body.user.password)
  @@ fun credentials request ->
  Endpoint.respond request
    (fun (user, token) -> Realworld_user_dto.response user token)
    (service.login credentials)
```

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
  let* decoded = Http.decode_body decoder request in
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

## Fully expanded login handler

Without `@@` or hidden partial application, the handler is approximately:

```ocaml
let login request =
  Endpoint.decode
    Realworld_user_dto.login_request_of_yojson
    (fun body request ->
      Endpoint.validate
        (Realworld_user_validation.credentials
           ~email:body.user.email
           ~password:body.user.password)
        (fun credentials request ->
          Endpoint.respond request
            (fun (user, token) ->
              Realworld_user_dto.response user token)
            (service.login credentials))
        request)
    request
```

The shorter version expresses the same nested callbacks without deeply nested
parentheses.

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

This continuation-based style keeps the success path visible while centralizing
the repeated error handling in `Realworld_endpoint`.

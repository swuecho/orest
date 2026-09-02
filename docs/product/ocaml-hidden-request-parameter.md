# Why `request` seems to disappear in the endpoint pipeline

The concise login handler contains this continuation:

```ocaml
Endpoint.decode decoder
@@ fun body ->
Endpoint.validate (credentials_from body)
@@ fun credentials request ->
Endpoint.respond request encode (service.login credentials)
```

At first glance, `fun body ->` appears to lose the request, while
`fun credentials request ->` appears to create it again. Neither happens.
There is one Dream request, and the endpoint helpers pass that same value from
one function to the next.

## Start with every parameter visible

The decode continuation can be written as:

```ocaml
fun body request ->
  Endpoint.validate
    (credentials_from body)
    (fun credentials request ->
      Endpoint.respond request encode
        (service.login credentials))
    request
```

This function receives two arguments:

1. `body`, produced by decoding the request body.
2. `request`, the original Dream request.

## A two-argument function is nested functions

OCaml functions are curried. This:

```ocaml
fun body request -> expression
```

means:

```ocaml
fun body ->
  fun request ->
    expression
```

Calling it with two arguments:

```ocaml
next body request
```

means:

```ocaml
(next body) request
```

The first call, `next body`, returns a function. The second call applies
`request` to that returned function.

## `Endpoint.validate` can be partially applied

`Endpoint.validate` has this shape:

```ocaml
let validate validation next request =
  match validation with
  | Ok command -> next command request
  | Error errors -> respond_with_validation_errors request errors
```

Supplying only `validation` and `next`:

```ocaml
Endpoint.validate validation next
```

returns a function waiting for its last argument:

```ocaml
fun request ->
  Endpoint.validate validation next request
```

This is partial application.

## The exact transformation

Begin with the explicit decode continuation:

```ocaml
fun body request ->
  Endpoint.validate (credentials_from body) next request
```

Expose its nested functions:

```ocaml
fun body ->
  fun request ->
    Endpoint.validate (credentials_from body) next request
```

The inner function is exactly what partially applying `Endpoint.validate`
returns, so it can be shortened to:

```ocaml
fun body ->
  Endpoint.validate (credentials_from body) next
```

The parameter was not moved, inferred, or deleted. The expression after
`fun body ->` returns a function that is waiting for `request`.

## Where the request is supplied

On successful decoding, `Endpoint.decode` executes:

```ocaml
next body request
```

Substitute the concise continuation for `next`:

```ocaml
((fun body -> Endpoint.validate (credentials_from body) validation_next)
   body)
  request
```

Evaluation happens in two steps:

```ocaml
(* 1. Supply body and obtain a function waiting for request. *)
let validation_handler =
  Endpoint.validate (credentials_from body) validation_next

(* 2. Supply the original Dream request to that function. *)
validation_handler request
```

This second step is where the apparently missing request is supplied.

## Why `request` appears again after validation

The validation continuation is:

```ocaml
fun credentials request ->
  Endpoint.respond request encode (service.login credentials)
```

On successful validation, `Endpoint.validate` invokes it with:

```ocaml
next credentials request
```

The `request` parameter here belongs to a new function at the next layer of
the pipeline. It receives the same request value that validation received.

```text
Dream
  -> login request
  -> decode ... request
  -> decode_next body request
  -> validate ... request
  -> validation_next credentials request
  -> respond request ...
```

The name `request` is repeated because each continuation accepts and forwards
the value. It does not represent a newly created request.

## A useful mental model

Read this:

```ocaml
fun body ->
  Endpoint.validate validation next
```

as:

```ocaml
fun body ->
  (* return the next request handler *)
  fun request ->
    Endpoint.validate validation next request
```

Whenever an endpoint helper is missing its final `request` argument, the
helper call is usually not executing yet. It is producing a handler that will
execute when the previous stage supplies the request.

## `@@` is unrelated to request threading

The operator:

```ocaml
function_ @@ argument
```

only means:

```ocaml
function_ argument
```

It helps avoid parentheses around anonymous functions. Currying, partial
application, and the calls `next body request` and `next credentials request`
are what carry the request through the pipeline.

## Prefer the explicit form while learning

The concise form is conventional but hides the returned request handler. When
learning or debugging the pipeline, expand it to:

```ocaml
fun body request ->
  Endpoint.validate validation
    (fun credentials request ->
      Endpoint.respond request encode operation)
    request
```

Once the request flow is clear, the partially applied form can be read as a
shorter spelling of the same function.

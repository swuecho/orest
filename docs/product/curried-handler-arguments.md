# Where a handler's arguments come from

A handler is written as a plain function with several arguments:

```ocaml
let p_update project id actor body _params =
  Entry_service.update_metadata service ~actor ~project_id:project id body
```

Nothing in that definition says where `project`, `id`, `actor`, or `body` come
from, and the endpoint declaration below never mentions them either:

```ocaml
Api.patch
  (project Route.(root / "entries" /: entry_id))
  p_update ~body:Registry_dto.update_body
  ~response:(entry_response "Updated entry")
  ~summary:"Update an entry" ~operation_id:"updateProjectRegistryEntry"
```

The arguments are not injected, and no reflection is involved. They are ordinary
curried application, and the route's *type* is what decides how many of them
there are.

## A route's type is a function type

`Route.t` has two type parameters:

```ocaml
type ('handler, 'result) t
```

Reading it as "applying this route's path parameters to a `'handler` produces a
`'result`" explains both ends:

```ocaml
Route.(root / "api" / "tags")             : ('r, 'r) Route.t
Route.(root / "api" / "articles" /: slug) : (Slug.t -> 'r, 'r) Route.t
```

A route with no parameters leaves the handler untouched, so its two parameters
are the same variable. Each `/:` adds one argument to the *left* of the handler
type. Two parameters give `Slug.t -> Int64.t -> 'r`, and so on. The route value
and the handler's leading arguments cannot disagree, because they are the same
type.

## `Route.apply` supplies the path arguments

```ocaml
val apply :
  ('handler, 'result) t -> Dream.request -> 'handler -> ('result, App_error.t) result
```

`apply` parses each parameter from the matched request and applies them in order.
Given `p_update : Project_id.t -> Entry_id.t -> User_id.t -> update -> 'p Lazy.t -> ...`
and a two-parameter route, `apply` consumes the first two arguments and returns
the rest:

```ocaml
User_id.t -> update -> 'p Lazy.t -> entry App_effect.t
```

That returned value is a function, not a result. Currying is what makes this
work: a five-argument OCaml function *is* a one-argument function returning a
four-argument one, so "applying two of five arguments" is just two calls.

## The compiler supplies the remaining three

`Endpoint`'s `compile` then applies what it has authenticated and decoded, in a
fixed order:

```ocaml
execute (operation context input decoded_request) ~on_success request
```

- `context` is the authentication policy's context. `Authentication.public` makes
  it `unit`; a `required` policy makes it the authenticated principal, or
  whatever a projection maps it to (see [Typed authentication
  contexts](typed-authentication-contexts.md)).
- `input` is the validated request body. Builders without a `~body` skip it, so
  their handlers have one argument fewer.
- `decoded_request` is the query and header parameters.

Each stage runs before the next, and a failure at any of them answers the request
without ever calling the handler.

## Why the parameters are a `Lazy.t`

The last argument is `'request Lazy.t` rather than `'request`. Parameters are
parsed and validated eagerly — a bad `?limit=` is answered before the handler
runs — and only the successful value is deferred.

The deferral exists so that `~request` can stay optional. A builder that omits it
falls back to `Request_decoder.no_input`, a decoder that is polymorphic in the
value it would produce precisely because it never produces one. Something must
still be passed as the handler's last argument, and only a thunk can stand in for
a value that does not exist. A handler that declares no `~request` ignores the
argument:

```ocaml
let p_get project id actor _ = Entry_service.get service ~actor ~project_id:project id
```

A handler that declares one forces it:

```ocaml
let p_resolve project id actor params =
  Entry_service.resolve service ~actor ~project_id:project id (Lazy.force params)
```

## The mental model

Read an endpoint declaration right to left. The route's type fixes the leading
arguments; the builder fixes the three that follow; the handler is an ordinary
function that happens to have exactly that arity. When the arity is wrong, the
compiler reports a function type that does not match — not a missing key, and not
a runtime error on the first request.

## Related

- [Type-indexed endpoint tutorial](type-indexed-endpoint-tutorial.md)
- [Typed authentication contexts](typed-authentication-contexts.md)
- [Endpoint implementation: without and with GADTs](endpoint-gadt-comparison.md)

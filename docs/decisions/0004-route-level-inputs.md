# 0004 — Query and header inputs are route arguments

## Context

[Decision 0003](0003-framework-scope-ergonomics-first.md) made a handler's inputs
curried arguments: the route's path parameters, then the authentication context, the
body, and last the decoded query and header parameters as a `'request Lazy.t`. The
laziness was load-bearing. It let every builder keep an optional `~request` whose
default was `Request_decoder.no_input`, a decoder polymorphic in the value it never
produced; an eager argument would have needed a value that does not exist.

Its cost landed on every endpoint. Fifty-three of the API's fifty-seven operations
declared no inputs and still took a trailing `_`. The four that did forced the thunk
with `Lazy.force`. And `Lazy.t` appeared in every compile error about a handler's
arity, so a newcomer's first type error named an implementation detail.

## Decision

A `Request_decoder.t` joins the route with `Route.( /? )`. It occupies no path segment,
and its value is one more route argument, applied by `Route.apply` in route order like
a path parameter's:

```ocaml
Api.get
  (project Route.(root / "entries" /: entry_id / "resolve" /? resolve_request))
  (fun project id tag actor -> service.resolve ~actor ~project_id:project id tag)
```

The builders lose `?request`, the handler types lose their `'request` parameter
(`'context -> 'output App_effect.t`, and with a body `'context -> 'input -> ...`),
and `Request_decoder` loses `decode_lazy` and `no_input`. An endpoint without inputs
has no argument for them. `Route.apply` reports invalid path parameters and inputs
together, as one `Invalid_input`, so a request with a bad `/:id` and a bad `?limit=`
still gets one response naming both.

## Alternatives

- **An eager, required `~request`.** Every endpoint would pass one, most of them
  `Request_decoder.succeed ()`, and every handler would take `()`: the trailing
  argument moves from a `_` to a `()`, and fifty-three declarations grow.
- **Keep the `Lazy.t`, and document it.** The ignored argument and the `Lazy.t` in
  diagnostics are the friction; documentation would describe it, not remove it.
- **Separate builders with and without inputs.** Doubles the builders, which letting
  the body codec decide body presence had just reduced to one per method.
- **Place inputs after the context.** Arguments would read path, context, inputs,
  body, but the route can only contribute leading arguments; placing its value after
  the context would need the compiler to thread a second route-typed value, which is
  the `~request` mechanism again.

## Consequences

Handlers read as the data they use: `fun project id actor -> ...`. An arity mistake is
reported as `int64 -> (unit, string) Endpoint.handler`, with no `Lazy.t`. The
contract did not move: 57 operations, identical parameters.

Inputs now sit between the path parameters and the context, not after the body, so
the argument order is path, inputs, context, body. The route is the one place that
decides a handler's leading arguments, which is also what makes a scoped prefix work;
a reader who knows `/:` knows `/?`.

This is wrong if an input must depend on authentication (for example a header whose
meaning depends on the principal): a route argument is decoded before the handler
receives the context. No endpoint does that today.

<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Deliver handler inputs as curried arguments

## What changed

A handler now receives its inputs as curried arguments after the route's path
parameters, in the order authentication context, body, parameters. `Handler_context` is
deleted.

```ocaml
(* before *)
let p_update project id context =
  service.update_metadata ~actor:(actor context) ~project_id:project id
    (Handler_context.body context)

(* after *)
let p_update project id actor body _ =
  service.update_metadata ~actor ~project_id:project id body
```

Two framework additions make that the shape a controller can actually use:

- `Authentication.map` and `map_effect` project a policy's context, so a controller
  declares `type context = User_id.t` once and every handler receives the acting user.
  `Endpoint.Controller.Make` needed no change — it already accepts any `context policy`.
- Parameters arrive as `'request Lazy.t`, forced by the handlers that declare a
  `~request`.

## Why

The controllers spent a line per handler translating the framework's opaque handler
context into the two things they wanted. `user_id` was copied verbatim into two
controllers, `actor context` appeared 64 times across four, and every body handler
opened by annotating `Handler_context.body context` with the type its `~body` codec had
already fixed. The four controllers lose 58 lines and every one of those accessor calls.

The cheaper fix — a shared `Web_support` module with `actor` and a body accessor — was
rejected deliberately. It hides the friction instead of removing it, leaves the
framework's default handler shape as the wrong one, and makes every new controller start
by importing a workaround.

The `Lazy.t` is the load-bearing decision and the part most worth reviewing. Parameters
are parsed and validated before the handler runs, so a bad `?limit=` is answered without
reaching it; only the successful value is deferred. The deferral is what lets `~request`
stay optional: a builder that omits it falls back to `Request_decoder.no_input`, which is
polymorphic precisely because it never produces a value, and only a thunk can stand in
for a value that does not exist. The cost is one ignored argument on handlers that take
no parameters. The alternative — separate `_with_request` builders — would double the
builder surface and break "one builder per method and request-body shape".

[`docs/decisions/0003-framework-scope-ergonomics-first.md`](docs/decisions/0003-framework-scope-ergonomics-first.md)
records why this was prioritized over the REST features the framework still lacks
(streaming and binary responses, multipart, conditional requests, pagination,
authorization in the contract, problem+json, idempotency keys, metrics), and why each
stays deferred until the registry needs it.

## Contract and architecture

No contract change. `make review` reports `contract matches baseline.json (57
operations)` and no generated index moved. The wire API is provably unaffected: the
route index, schema index, and error index are byte-identical across a change that
touched 38 files.

One route was rewritten to go through its scope rather than spelling the prefix out by
hand (`getProjectRegistryVersion`), which the unchanged route index confirms is
behaviour-preserving.

`Handler_context` leaves the module map (105 modules, was 106). `endpoint.mli` is 369
lines.

## Verification

- `make verify` (check + docs + check-client) passes.
- `make check`: contract baseline, route index, schema index, error index, endpoint
  conventions, hygiene, architecture map and rules, module map, docs graph, and trace all
  pass; the full suite passes via `dune build @all @runtest`.
- New framework test `test_projected_authentication_context` pins the three properties of
  the projection: the projected value reaches the handler, the documented security is
  unchanged, and a failed authentication is reported before the projection runs.
- `endpoint_type_safety_test.ml`'s request/handler mismatch case was rewritten. After
  `Handler_context` was deleted it would have passed for the wrong reason — an unbound
  module rather than the type error it exists to pin — so it now states the mismatch as
  `(_params : string Lazy.t)` against an `int64` decoder.
- The executable tutorial (`make docs-examples`, run by `make check`) compiles and runs
  its OCaml blocks, so the documented handler shape is the one that typechecks.
- `make check-client` regenerates the TypeScript client, typechecks it, and builds the UI
  against the unchanged OpenAPI document.

## Also in this branch

`docs/product/ocaml-hidden-request-parameter.md` taught currying through an
`Endpoint.decode` / `validate` / `respond` pipeline that no longer exists anywhere in the
framework — a stale premise, not a stale paragraph. It is rewritten as
[`curried-handler-arguments.md`](docs/product/curried-handler-arguments.md) against the
mechanism that does exist: a route's type as a curried function type, `Route.apply`
consuming the path arguments, and the compiler applying the remaining three. Every
snippet in it is quoted from current source.

A third planned item — making a parameterized route prefix a first-class value like
`Group.t` — was investigated and **not** built. The polymorphism caveat is real (the
partially applied `Route.scope` is monomorphized by its first use), and a record with a
universally quantified field does fix it, but the two controllers declare 3 prefixes and
use them at 43 call sites, so it trades 43 worse call sites for 3 better declarations.
What was actually missing was the explanation: each controller had rediscovered the
eta-expansion and commented it locally. `Route.scope` now documents the idiom and why the
value form fails, and the controllers point at it. The reasoning is recorded in the
decision record.

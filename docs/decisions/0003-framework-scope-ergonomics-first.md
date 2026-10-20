# Framework scope: ergonomics for the registry API, not REST feature completeness

**Status: amended by [ADR 0005](0005-server-rendered-applications.md) (2026-10-20).** A
second consumer, a Campfire port, revives the deferred HTML, redirect, form-body, and
cookie items. The rest of the gap list stays deferred under the rule below.

## Context

`orest_web` is a reusable library, and a survey of it against what a general REST
framework offers produces a long gap list: the success response is closed at
`Json | No_content` (`orest-web/response.mli`), so there is no binary body, stream,
SSE, or redirect; the only request body is JSON, so there is no multipart upload or
form body, and `Api_contract.parameter_location` has no `cookie`; there is no
conditional-request support, so no `304` and no `If-Match` optimistic concurrency;
pagination is application code (`registry_controller.ml` declares `limit`/`offset`
twice); authorization is invisible to the contract, so the generated indices cannot
say who may call an operation; the error body is not RFC 9457 problem+json; there is
no idempotency-key middleware and no metrics endpoint, though `observability/`
ships a Prometheus config.

Each of those is a real gap for *some* API. None of them is a gap for the API this
repository actually serves. The registry is a JSON-in/JSON-out, bearer-authenticated,
project-scoped CRUD surface; it uses none of streaming, uploads, cookies, conditional
requests, or scope-based authorization, and adding them would be speculative
generality paid for by every reader of the framework.

What the registry does exercise, heavily, is the handler surface, and there the same
boilerplate repeats across every controller:

- `let user_id (authenticated : Account.t Authentication.authenticated) = …` is
  copied verbatim into `registry_controller.ml` and `workspace_controller.ml`;
- `let actor context = user_id (Handler_context.auth context)` follows it, and
  `actor context` then appears 67 times across the four controllers — up to three
  times in a single handler;
- every body handler opens with `let (request : Some_dto.input) = Handler_context.body
  context in`, with the annotation there only to name the type the `~body` codec
  already fixed;
- a parameterized route prefix must be written as a function
  (`let project route = Route.scope … route`) with a comment explaining that it is a
  function so its result type stays polymorphic.

The framework hands the handler an opaque `Handler_context.t` and a principal it has
no opinion about; the application then spends a line per handler translating both
into the two things it wanted, the actor and the body.

## Decision

Framework work is prioritized by the friction it removes from the registry
controllers, not by the distance to a feature-complete REST framework. Concretely,
in order:

1. **A context projection.** `Authentication` gains `map` and `map_effect` over a
   policy's context, so a controller declares `type context = User_id.t` once and every
   handler receives the actor directly. `Endpoint.Controller.Make` needs no change: it
   already accepts any `context policy`. This makes `actor` the framework's own
   accessor (`let actor = Handler_context.auth`) and deletes the unwrapping helper.

   It does **not** remove the 67 call sites: the handler still receives a context and
   still asks it for the actor, so `actor context` survives as an accessor call. Only
   item 2 removes those. This was measured on the prototype, not assumed.
2. **Handler inputs without an accessor call.** The auth context, the body, and the
   parameters reach the handler as curried arguments, in that order, after the route's
   path parameters. `Handler_context` is deleted. A handler reads
   `fun project id actor body _ -> service.update ~actor ~project_id:project id body`,
   and the DTO annotation disappears because the type is inferred from the `~body`
   codec. All 64 `actor context` sites and every `Handler_context.body context` are
   gone; the four controllers lose 57 lines.

   Parameters arrive as a `Lazy.t` and are forced by the four handlers that declare a
   `~request`. This is not incidental: the laziness is what lets a builder keep an
   optional `~request` whose default is the polymorphic `Request_decoder.no_input`. An
   eager parameter argument would have to be produced for endpoints that declare no
   inputs, and `no_input` has no value to produce. The cost is one ignored argument on
   the handlers that take no parameters.
3. **A parameterized prefix stays a function**, and the framework owns the reason.
   This item was specified as "make the scope first class, like a `Group.t` value" and
   that turned out to be the wrong change; it is recorded here rather than built.

   The caveat is real — `let project = Route.scope Route.(root /: project_id)` compiles,
   and then the *second* endpoint using it fails, because the partial application is a
   value and the value restriction leaves its route type weakly polymorphic. A record
   with a universally quantified field does fix it
   (`{ under : 'm 'r. ('m, 'r) t -> ('a -> 'm, 'r) t }`, confirmed to compile), and a
   `Route.scoped` constructor could build one from a `param`.

   It was rejected on where the cost lands. The two controllers declare 3 prefixes and
   use them at 43 call sites, which would all become `project.under Route.(...)`. That
   trades 43 worse call sites for 3 better declarations. Folding the scope into
   `Endpoint.Controller.Make` instead does not fit either: the workspace controller
   mixes team-scoped, project-scoped, and unscoped endpoints in one controller, so a
   single per-controller scope cannot express it, and `?group` cannot carry a parameter
   because an optional argument cannot change another argument's type.

   What was missing was not a value, but the explanation: each controller had
   rediscovered the eta-expansion and commented it locally. `Route.scope` now documents
   the idiom and why the value form fails, and the controllers point at it.

Anything on the gap list above is deferred until the registry needs it. A deferred
item is not a backlog entry; it is revived by a concrete requirement.

Items 1 and 2 are built. Item 3 is answered by documentation, for the reason recorded
under it.

## Alternatives

- **Close the gap list first, on the theory that a reusable library should be
  complete.** Rejected: it widens the public surface, and every one of those features
  would ship untested by the only application in the repository. `make check`'s
  guarantees come from artifacts derived from code that is actually exercised; a
  streaming response no endpoint returns is documentation that cannot be verified.
- **Fix the boilerplate in the application instead — a shared `Web_support` module
  with `actor` and the body accessor.** This is the cheaper change and it was
  rejected deliberately: it hides the friction rather than removing it, leaves the
  framework's default handler shape as the wrong one, and every new controller starts
  by importing a workaround. The duplication across two controllers is the evidence
  that the default belongs in the framework.
- **Keep the gap list as an open roadmap in `docs/product/`.** Rejected: an unranked
  list of features nothing needs reads as a commitment, and invites contributions that
  the registry cannot review against a real caller. This record is the durable form —
  the gaps are written down once, with the reason they are not being built.
- **Make `orest_web` explicitly registry-specific.** Rejected: the layering that keeps
  the framework independent of the domain is what makes the contract artifacts
  possible. Ergonomics-first is a prioritization rule, not permission to let domain
  types into the framework; the context projection above is generic precisely so the
  framework never learns what an `Account` is.

## Consequences

The framework stays small and every part of it has a caller, so the derived artifacts
keep covering all of it. Controllers get shorter and the next one starts from a
default that fits.

The cost is that the first application needing a file download, an upload, or a `304`
pays for the widening, and item 2 is a breaking change to every handler signature. It
was worth doing at four controllers rather than forty: the change touched 33 files,
and the contract did not move — 57 operations before and after — so the wire API is
provably unaffected by it.

This record is wrong if `orest_web` acquires a second application with different
needs, or if the registry itself grows one: an artifact upload, an export endpoint, or
concurrent edits needing `If-Match` each revive a specific deferred item, and the
prioritization rule then has to be re-argued rather than assumed.

# 0004 — A transport-neutral core with server, OpenAPI, and client interpreters

**Status: implemented (2026-10-20).** The Phase 0 spike chose the design, and Phases
1–5 have landed. Each phase's result section records what shipped and where it
departs from the step it implements. The plan below is kept as written, so that a
reader can compare it with those results.

## Context

`orest_web` describes an endpoint once, and the OpenAPI document, the route index, the
contract baseline, and the mock server are derived from that description. Tapir, the
library this design follows ([OCaml client](../product/ocaml-client.md) calls this "the
tapir-style property"), goes two steps further. Its endpoint description has no server
in it, and it *interprets* one description as a server, a document, and a typed client.
`orest_web` does neither today, for three reasons.

**The description is fused with Dream.** Nine core modules name `Dream` in their
interfaces or implementations:

| Module | What it takes from Dream |
| --- | --- |
| `Route` | `Dream.param` in `apply`; the pattern syntax |
| `Request_decoder` | `Dream.request` in `decode`; `Dream.query`/`queries`/`header` |
| `Request_body` | body streaming, `Content-Type`/`Content-Length`, a `Dream.field` for the size limit |
| `Authentication` | `resolve : … -> Dream.request -> …` |
| `Response` | `Dream.status`, and `render` returns `Dream.response` |
| `Error_policy` | `Dream.status` in the registry and catalogue, `Dream.json`, `Dream.error` logging, `guard` over `Dream.handler` |
| `Endpoint` | `t = { contract; handler : Dream.handler }`, `dream_routes` |
| `Endpoint_operation`, `Request_id` | `Dream.field` plumbing for middleware |

`Endpoint.t` keeps only the type-erased `Api_contract.operation` and a compiled
`Dream.handler`. The typed description is gone once a builder returns, so nothing but
Dream can ever consume it.

**Every codec decodes in one direction only.**

- `Scalar_codec` has `parse : string -> 'a`, with no inverse.
- `Request_decoder` is a record of decode-only closures. Its `let+` takes an
  arbitrary `'a -> 'b`, so a decoded record cannot be turned back into query strings.
- `Api_codec.Request` only decodes, and `Api_codec.Response` only encodes.

A client has to go the other way: it encodes path parameters, query, headers, and body,
and decodes the response.

**The OCaml client is untyped at the call and generated.** `Api_client` calls by
`operation_id` with string-keyed arguments. `client_generator` writes a facade so that
call sites get labels, and the consumer supplies its own decoders.

[The typed-payloads plan](../history/typed-payloads-plan.md) (step 3c) already looked at
a codegen-free typed client and rejected it for two reasons. This record changes the
design so that neither reason applies:

1. *"An endpoint list is homogeneous, so the response type is hidden behind an
   existential."* That is true for a list, but a client does not need the list. Tapir's
   client takes the **named, typed endpoint value**, for example
   `Registry_api.get_entry`. Only the server consumes the list, and it never needs a
   type back out. The fix is to keep the typed description as a first-class value
   instead of compiling it away.
2. *"A single codec that owns both directions makes `contramap` partial."* That is true
   only when both directions share one type. Here the server and the client each work at
   the type they actually have. A response codec becomes `('domain, 'wire) t`: the
   server encodes `'domain` by way of `contramap` to `'wire`, and the client decodes JSON
   to `'wire`. Neither direction needs an inverse that does not exist.

[ADR 0003](0003-framework-scope-ergonomics-first.md) makes framework work earn its place
through a real caller. This plan has three callers:

- the integration tests, which today assert on raw JSON and would make typed calls
  through an in-process client;
- the OCaml client consumers that `client_generator` serves now;
- extracting `orest_web` as a standalone framework, which is the "second application"
  condition that ADR 0003 names as what would make it wrong.

## Decision

`orest_web` is split into a **description core** that knows nothing about any HTTP
server, and **interpreters** for it. The work starts with the two foundations that
everything else rests on: a transport-neutral request and response, and a bidirectional
`Scalar_codec`.

### Target layout

| Package / library | Contents | May depend on |
| --- | --- | --- |
| `orest-web` (core) | `Http`, `Scalar_codec`, `Route`, `Request_decoder`, `Api_codec`, `Response`, `Error_policy`, `Authentication`, `Spec`, `Endpoint` | `openapi`, `app_kernel`, `validation_support`, `dto_support`, `yojson`, `ptime`, `lwt`, `logs`; **not** `dream` |
| `orest-web.runtime` (Dream server interpreter) | `Dream_adapter` (today's `dream_routes`/`handler`), `Endpoint_operation`, `Request_id`, and the existing middleware stack | core, `dream` |
| `orest-web.client` (client interpreter) | `Client.call` over the existing `Api_client` transport abstraction | core |
| `orest-web.openapi` | unchanged; the document is built from specs | — |

### The core shapes

A request and response with no server in them. The values that Dream middleware stores
in `Dream.field`s today become explicit fields, filled in by the adapter:

```ocaml
(* orest-web/http.mli *)
type meth = [ `GET | `POST | `PUT | `PATCH | `DELETE | `HEAD ]

type request = {
  meth : meth;
  path : string;
  path_params : (string * string) list;   (* filled by the router that matched *)
  query : (string * string) list;
  headers : (string * string) list;       (* looked up case-insensitively *)
  body : Body.t;                          (* a bounded pull stream *)
  request_id : string option;
  body_limit : int;
}

type response = { status : int; headers : (string * string) list; body : string }
```

A scalar codec that round-trips, where `print` must be a right inverse of `parse` on
every value `parse` produces:

```ocaml
type 'a t = { schema : Yojson.Safe.t; parse : string -> ('a, string) result;
              print : 'a -> string }

val make : schema:Yojson.Safe.t -> parse:(string -> ('a, string) result)
           -> print:('a -> string) -> 'a t
val map : ('a -> 'b) -> ('b -> 'a) -> 'a t -> 'b t
val refine : ('a -> ('b, string) result) -> ('b -> 'a) -> 'a t -> 'b t
val enumeration : print:('a -> string) -> 'a list -> 'a t
```

An endpoint **spec** has no handler and no `resolve`. **Implementing** it binds the
server logic, and only the result is type-erased:

```ocaml
(* shared by server and client *)
let list_entries () =
  Spec.get ~tags ~security:bearer_required ~operation_id:"listProjectRegistryEntries"
    ~response:(Response.json Entry_dto.list_codec)
    Route.(root / "api" / "projects" /: project_id / "entries" /? list_params)

(* server: path parameters, then query inputs, then the context, then the body *)
Endpoint.implement (Registry_api.list_entries ()) ~auth (fun project params actor () -> …)

(* client: the same arguments, minus the context *)
Client.call client (Registry_api.list_entries ()) project params ()
  : (Entry_dto.wire list, Client.error) result Lwt.t
```

Query inputs are part of the route (`/?`), just as path parameters are. An endpoint with
no query inputs therefore has no argument for them. An endpoint with no body has a
`unit` body. As a result there is one spec type, one `implement`, and one `call` for
every method.

A spec is a `unit ->` function, not a value. That is the existing idiom
([`Route.scope`](../../orest-web/route.mli)) and the `routes` library's: the route's
result type `'r` must stay polymorphic, so that the server can instantiate it with
"context → body → effect" and the client with "body → client result". A value would be
weakly polymorphic, and its first use would fix `'r` for every other use. The spec's
`.mli` declares it as `unit -> …`, and a value definition fails to match that interface
(see [Phase 0 result](#phase-0-result)).

## Plan

Every phase:
- keeps `make verify` green;
- leaves `contract/baseline.json` and the generated indices unchanged, unless the phase
  says otherwise (`make review` must show no contract delta, which is the reviewer's
  proof that the wire API did not move);
- adds tests that would fail if the new direction were broken.

Line counts are rough estimates for sizing the review.

### Phase 0 — Spike: one endpoint through both interpreters (throwaway)

In a scratch test under `orest-web/test/`, build `get`, `post` with a body, and a
no-input endpoint as `unit ->` specs. Implement them for Dream and call them through a
minimal in-process client. Then check:

- optional arguments, `Route.scope`, and the polymorphic `'r` all typecheck at both
  instantiations;
- what the error messages look like when a handler or a client call has the wrong
  arity.

**Exit:** pick Option B (`unit ->` specs) or Option A (see
[Alternatives](#alternatives)) and amend this record. Nothing is merged.

#### Phase 0 result

**Run on 2026-10-20.** The spike lives at `orest-web/test/spike_0004/`: 463 lines of
interpreters and 316 lines of endpoints and checks. It is uncommitted and is deleted
once this record is accepted. It built the same three endpoints in **both** designs:
- `GET /projects/:project/notes` with two query inputs;
- `POST /projects/:project/notes` with a validated body and a `201`;
- `GET /health` with no inputs.

Both were served by Dream and called through an in-process client over the server's own
handler. All ten checks pass in both designs: the path and query round-trip, the body is
encoded and validated, `201` and `422` are returned, a missing token gives `401`, and the
no-input call works.

**Decision: Option B**, with three amendments that are now part of the plan:

1. **Query inputs are route segments (`Route.(… /? params)`), not a `?request`
   argument.** A bidirectional "no input" decoder cannot be the default of an optional
   argument. The default fixes the parameter's type, and the compiler rejects every
   other use:
   `(int option, int option) Query.t … expected … (unit, unit) Query.t`. The current
   `no_input` avoids this only through `Lazy.t` and a value that must never be forced,
   which has no encode direction. In the route, an endpoint without query inputs has no
   argument for them, so `no_input` and `Lazy.t` are both deleted. This affects the 4
   endpoints that declare `~request` today.
2. **One spec type for every method.** An endpoint with no body has the `unit` body
   codec, so `Spec.t` has one shape, and there is one `Endpoint.implement` and one
   `Client.call`. GET handlers end in `()`, where they end in `_` today. The handler
   order becomes path parameters, query inputs, context, body. Compared with
   [ADR 0003](0003-framework-scope-ergonomics-first.md), the query inputs move ahead of
   the context.
3. **`lib/api` interfaces are what stop a spec being written as a value.** With the
   interface `val health : unit -> ('r, 'r, …) Spec.t`, a value definition is rejected
   where it is defined, with the hint "Did you forget to wrap the expression using
   fun () ->?". Without an interface, the error appears only at the *second* use and
   names the other interpreter's tail type, which is hard to trace back.
   `check_conventions` requires an `.mli` for every `lib/api` module.

What the spike measured:

| Question | Option B (`unit ->` specs) | Option A (context first, fixed tail) |
| --- | --- | --- |
| A spec in an `.mli` | `unit -> (Project_id.t -> note_query -> 'r, 'r, unit, unit, note list, note_wire list) Spec.t`: six parameters | `(Project_id.t -> note_query -> unit -> note list io) Spec.t`: one parameter |
| Interpreter types | `implement : ('fn, 'ctx -> 'b -> 'out io, 'bw, 'b, 'out, 'ow) spec -> auth:'ctx auth -> 'fn -> endpoint` | `implement : 'fn spec -> auth:'ctx auth -> ('ctx -> 'fn) -> endpoint` |
| What the client receives | the wire type; `contramap` stays total | the domain type; every response needs a domain parser (the spike re-ran `Title.parse` and the id constructors on server output) |
| Request bodies | the client sends the wire DTO | the client sends the domain value; every body needs a domain→JSON encoder (18 request DTOs) |
| Client errors | `Client.error` with status, code, and message | must be decoded back into `App_error.t`; unknown codes and transport failures collapse into `Infrastructure_failure`, and validation details are flattened |
| Client call missing an argument | `This expression should not be a unit literal, the expected type is note_query` (same in both) | same |
| Handler missing an argument | the arguments shift, so the error points at the body pattern: `matches values of type unit … expected … string` | `should not be a unit literal, the expected type is note_query` (clearer) |
| Argument order vs ADR 0003 | query moves ahead of the context | the context moves to the front of all 55 handlers |

Option A has the more readable types. Option B keeps the wire/domain split that
[the typed-payloads plan](../history/typed-payloads-plan.md) showed is necessary. A's
legibility is paid for with an inverse for every codec in both directions, and with a
lossy error type on the client. B's cost is long but regular `.mli` lines. Phase 4 adds
abbreviations for them, for example
`type ('fn, 'r, 'out, 'ow) Spec.no_body = ('fn, 'r, unit, unit, 'out, 'ow) Spec.t`.

The spike also confirmed three smaller points:
- `Route.scope` used as a prefix function works at both instantiations.
- The getter-based query decoder round-trips through `let+ … and+`. A getter attached
  to the wrong field of the same type is not caught by the type checker, as predicted
  (Phase 3's round-trip tests cover it).
- `effect` is a keyword in OCaml 5.4, so no new module or type may use that name.

### Phase 1 — Transport-neutral request and response (behavior-preserving)

1. Add `orest-web/http.ml(i)` with the types above, an int-backed status and named
   constants such as `Http.Status.unprocessable_entity`, and a case-insensitive header
   lookup.
2. Move `Route.apply`, `Request_decoder.decode`, `Request_body`,
   `Authentication.resolve`, and `Response.render` onto `Http.request` and
   `Http.response`.
3. `Error_policy`:
   - responds with `Http.response`;
   - takes `Http.status` in `register`, `make ~error_status`, and the catalogue;
   - logs through a `Logs` source;
   - splits `guard`: the endpoint-level guard stays in core over `Http` handlers, and
     the server-wide guard moves to the runtime over `Dream.handler`.
4. `Endpoint.t = { contract; handle : Http.request -> Http.response Lwt.t }`.
   `dream_routes` and `handler` move to `orest-web.runtime` as `Dream_adapter`. The
   adapter:
   - builds the `Http.request`, taking `path_params` from `Dream.param` for the names
     the contract lists;
   - sets the operation field for telemetry from the contract;
   - copies the response back to Dream.
5. `Endpoint_operation` and `Request_id` move to the runtime. The `json_body_limit`
   middleware is replaced by `body_limit`, which the adapter fills from server settings.
6. Drop `dream` from `orest-web/dune`. In the same change, teach
   `scripts/architecture_map.ml --rules` a forbidden-external-dependency list
   (`orest_web` must not list `dream`), so the property is enforced from the commit that
   makes it true.
7. Update call sites:
   - the six `~status` arguments in `lib/`;
   - the four controller `routes` helpers that call `Endpoint.dream_routes`;
   - `orest-web/runtime/server.ml` and `router.ml`.

**Tests:** new `orest-web/test` cases drive `Endpoint.handle` with literal
`Http.request` values and no Dream in the test's libraries. This proves the core runs
without Dream. The existing app and conformance tests must pass unchanged.

**Size:** about 10 core modules plus the runtime adapter; roughly 600–900 changed lines.

#### Phase 1 result

**Implemented on 2026-10-20.** `orest_web` no longer lists `dream`, and
`make architecture-rules` fails if it does again. The contract and the generated
indices did not move. `orest-web/test/core/` runs the endpoint pipeline over literal
`Http.request` values in a test stanza that links no server.

Where it departs from the steps above:

- **`Http.status` is Dream's status type, structurally.** It is the same closed
  polymorphic variant, with `Http.status_to_int` and `Http.int_to_status`, rather
  than an int with named constants. Every existing `~status:` argument compiles
  unchanged, and the adapter passes a status through with no conversion.
- **`Http.request` carries only what the core reads**: headers, query, matched path
  parameters, a pull-stream body, the request id, and an optional body limit. There
  is no method or path; nothing in the core asks for them.
- **`Error_policy.respond_error` is pure** (`t -> Http.request -> App_error.t ->
  Http.response`). It logs infrastructure failures through a `Logs` source,
  `orest.web`, which Dream's reporter prints. The log line keeps its `[X-Request-Id]`
  prefix but loses the tag Dream added for its own internal request number.
- **`Dream_adapter` has five functions**: `routes`, `handler`, `respond_error`,
  `guard`, and `limit_json_body`. The runtime's router fallbacks, rate limiter, and
  deadline middleware answer through `Dream_adapter.respond_error`.
- **`Endpoint.check_unique` is public**, so that the adapter rejects duplicate
  routes before routing, as `dream_routes` did.
- **The four controller `routes` helpers were deleted**, not updated. Nothing called
  them, since the server takes endpoint lists, and with them gone `lib/web` names no
  Dream type.
- **A path parameter the request lacks is reported as `is required` (422).** This
  happens only when a handler is called without a router. Before, `Dream.param` raised
  inside the endpoint's exception boundary and the answer was a 500.
- `test/error_model_test.ml` now drives the core responder directly and no longer
  links Dream.

### Phase 2 — Bidirectional `Scalar_codec`

1. Change `Scalar_codec` to the shape above. Every built-in prints its canonical form:
   - `bool` prints `true`/`false`, `date` prints `YYYY-MM-DD`, and `date_time` prints
     RFC 3339;
   - `id` prints the decimal string;
   - `or_else` prints with its left codec;
   - `brand` is unchanged.
2. `enumeration` takes `~print` and the list of values, and builds `parse` from them.
   The compiler checks that `print` is total, which replaces today's
   `(string * 'a) list`, where a missing value is only discovered at runtime.
3. Update about 26 call sites in `lib/web` and `orest-web`: 8 `map`, 10 `refine`, 4
   `enumeration`, 2 `or_else`, 2 qualified `map`. Each one names the inverse its domain
   type already exports (`Entry_id.to_int64`, `Tag_name.to_string`, …). 25 of the 27
   domain interfaces already expose one; add the missing inverses.

**Tests:** a round-trip law test for every built-in codec (`parse (print x) = Ok x` over
a table of values, including edge cases such as `Int64.min_int` and leap days), plus one
test per application codec through its call site. Run `make mutation` on
`scalar_codec.ml`: a mutant that breaks `print` must be killed.

**Size:** about 300 lines.

#### Phase 2 result

**Implemented on 2026-10-20.** `Scalar_codec` has the shape above, with `print` as a
public accessor. The contract and the generated indices did not move.

- **Call sites:** 18 in `lib/web` (`map` over five id kinds and the version number,
  `refine` over `Tag_name`, `Entry_kind`, `Entry_status`, and `Pagination`) and 8 in
  the framework's own tests. No application code used `enumeration`, `or_else`, or
  `make`; the 4 `enumeration` sites counted above were all in tests.
- **Inverses:** only `Pagination.Limit` and `Pagination.Offset` lacked one; both gained
  `to_int32`.
- **Canonical printing:** `float` prints the shorter of `%.15g` and `%.17g` that parses
  back exactly. `date_time` prints UTC with the fewest of 0, 3, 6, 9, or 12 fractional
  digits that keep the instant exact. `or_else` prints with its left codec, so the law
  holds only when the left codec parses back what it prints for every value the right
  one produces; the interface says so.
- **Tests:** `orest-web/test/property_test.ml` checks the law for every built-in
  codec, `map`, `brand`, `or_else`, and `enumeration`, at the edges (`min_int`,
  `Ptime.max`, one picosecond past the epoch, `1. /. 3.`), and pins the canonical
  forms. `make mutation` needs the 5.3 devcontainer, so three hand-made mutants stood
  in for it: always printing 15 float digits, never printing fractional seconds, and a
  constant `id` printer. Each failed the law test.
- **Not yet covered:** a round-trip test of each application codec through its call
  site. The codecs are private to the controllers, so it arrives with Phase 3's test
  that `Route.format` and `Route.apply` agree for every route in the app.

### Phase 3 — Bidirectional route, inputs, and bodies

1. `Route.format : ('fn, 'r) t -> (string -> 'r) -> 'fn` uses continuation-passing to
   build the curried function that turns path arguments into a percent-encoded path.
2. `Request_decoder` becomes `('r, 'a) t`. Each field carries a getter, so the
   applicative `let+ … and+` still builds the record and `encode` can read the fields
   back:

   ```ocaml
   let+ kind = optional_query ~name:"kind" kind_codec |> field (fun p -> p.kind)
   and+ tag  = optional_query ~name:"tag"  tag_codec  |> field (fun p -> p.tag)
   in { kind; tag; … }
   ```

   Other changes:
   - A decoder enters a route with `Route.(… /? decoder)` and becomes the handler's
     argument after the path parameters.
   - The `?request` builder argument, `no_input`, and `Lazy.t` are deleted. This
     affects the 4 endpoints that pass `~request` and the 4 `Lazy.force` sites in
     `registry_controller.ml`; every other handler loses its trailing `_`.
   - A decoder used directly, with no record, has an identity getter.
   - `default` encodes the value it was given.
   - `validate` takes the inverse.
3. `Api_codec.Request` gains `encode : 'wire -> Yojson.Safe.t`.
   `Api_codec.Response` becomes `('domain, 'wire) t` with `decode`, and `contramap`
   stays total: `('domain -> 'wire) -> ('wire, 'wire) t -> ('domain, 'wire) t`.
4. Derive both JSON directions for wire types:
   - request DTOs add `to_yojson`;
   - response types and their id, enum, and `Timestamp` fields add `of_yojson`;
   - the `response_codec` deriver in `ppx_openapi_schema` emits `decode`.

**Tests:**
- `Route.format` and `Route.apply` agree, for every route in the app (a generic test
  over the spec list once Phase 4 exists, and a fixture until then);
- a JSON round-trip for every response codec (`decode (encode d) = Ok (to_wire d)`);
- an encode/decode round-trip for every multi-field request decoder. This catches a
  getter attached to the wrong field of the same type, which the type checker cannot.

**Size:** about 800 lines, mostly derivations and DTO attributes. It lands in two
commits: 3a (items 1–2: the route and its query inputs) and 3b (items 3–4: JSON
codecs in both directions).

#### Phase 3a result

**Implemented on 2026-10-20.** The contract and the generated indices did not move.

- `Request_decoder.t` is `('r, 'a) t`, with `encode`, `field`, and the `location` of
  each encoded input. `validate` needs no inverse after all: encoding reads the
  record `'r`, which `validate` leaves alone, and a route-ready decoder gets back to
  `('a, 'a) t` through a `field` getter.
- `Route` gained the `Query` constructor, `( /? )`, `format`, and `target`. Path
  segments are percent-encoded except for RFC 3986 unreserved characters.
- `?request`, `no_input`, `decode_lazy`, and `Lazy.t` are gone. The handler types are
  `('context, 'output) handler` and `('context, 'input, 'output) body_handler`, and
  the argument order is path parameters, query inputs, context, body.
- In `lib/web`, 50 handler definitions lost their trailing `_`, and the 4 that took query inputs
  now take them after their path parameters (`listProjectRegistryEntries`,
  `resolveProjectRegistryEntry`, `listProjectActivity`, `listEntryActivity`).
  `Pagination.limit` and `offset` now return `Limit.t` and `Offset.t`, so a getter has
  an exact inverse; the repository converts with `to_int32`.
- The application's two multi-field decoders have a different type for every field,
  so a swapped getter there is a type error. The framework's round-trip test covers
  the case where two fields share a type, and shows that it catches the swap.
- **Tests:** `orest-web/test/core` checks the query round trip and that `format` and
  `apply` agree, with no server linked, on a scoped route with a header input, `/`,
  `?`, `#`, `%`, and UTF-8 in a segment. `endpoint_test` sends formatted targets
  through Dream's router and gets the same arguments back. The type-safety test now
  checks that a query input's type must match the handler.
- **Still open:** the round trip for every route in the app. Before Phase 4,
  `Endpoint.t` erases its route, so only the fixtures exercise `format`. The test
  above also had to build its route with a `unit ->` function, because one route
  value cannot serve both `apply` and `format`: the value restriction that Phase 0
  predicted for specs.

#### Phase 3b result

**Implemented on 2026-10-20.** The contract and the generated indices did not move.

- `Api_codec.Request.make` takes `~encode`, and `encode` returns
  `Yojson.Safe.t option`: `None` is "send no body", for `no_body` and for `None`
  under `optional`.
- `Api_codec.Response.t` is `('domain, 'wire) t` with `decode`. `make` builds a
  `('wire, 'wire) t`, and `contramap` generalized to
  `('domain -> 'mid) -> ('mid, 'wire) t -> ('domain, 'wire) t`, so it composes without
  an inverse. `list` and `wrap` decode too.
- `Response.success` keeps the wire type existential, so no `Endpoint` signature
  changed. Phase 4's specs will expose it for the client.
- `response_codec` passes `~decode:<name>_of_yojson`, and `request_codec` passes
  `~encode:<name>_to_yojson`. The `patch` deriver attaches `[@to_yojson]` encoders, and
  `Json_field` gained `to_yojson` and `present_to_yojson`; an `Absent` field equals its
  `[@default]`, so it is omitted rather than sent as `null`.
- DTOs derive the missing direction: 16 response DTOs and 4 domain wire records
  (`Entry`, `Project`, `Team`, `User_summary`) now derive `yojson`, and 16 request
  DTOs plus the 2 nested account records add `to_yojson`. `Account_dto` exports its
  `user` wire record, because `response_codec`'s type names it.
- Test helpers that only ever encoded now contramap onto an identity JSON codec, so a
  test client decodes raw JSON.
- **Tests:** `test/derived_request_test.ml` checks derived request, patch (absent,
  null, and set), optional, no-body, response, and wrapped list codecs in both
  directions. A new `test/wire_codec_test.ml` checks the law for every hand-written
  domain wire codec (`Id`, the five id kinds, six validated strings, four enums, and
  `Timestamp` at microsecond precision), directly and through text. Derived records
  inherit the law from these fields, because ppx_deriving_yojson generates both
  directions from one declaration.

### Phase 4 — `Spec` and `Endpoint.implement`

1. Add `Spec` with one builder per method, matching today's optional arguments, minus
   the handler and `?request`. All builders return the same `Spec.t`; an endpoint with
   no body gets the `unit` body codec. Abbreviations such as `Spec.no_body` keep the
   `lib/api` interfaces short. Security is described by a mode-indexed value
   (`unit`/`optional`/`required`), and `Authentication.policy` gains the same index.
   `implement` therefore refuses, at compile time, a public policy for a spec that
   documents a required token.
2. Specs live in a new `lib/api` library (zone `Api`). It depends only on the core,
   `lib/domain`, and DTO support, so a client links it without the application or
   infrastructure. Controllers implement the specs.
3. Migrate all 55 endpoints in the four controllers and the two health probes in
   `orest-web/runtime/health.ml`. This is mechanical, and the contract baseline proves
   it: the 57 operations stay byte-identical.
4. Build the OpenAPI document, the route, schema, and error indices, the mock server,
   and the contract check from the **spec list**. `Harness.contract_endpoints` and its
   stub services are deleted.
5. Update the review tools: `make trace` and `make routes` link to both the spec and
   its implementation, and the module map gains the `lib/api` interfaces.

**Size:** large but mechanical; most of the 55 declarations move file. Split it into
one pull request per controller if the diff is too long to read.

#### Phase 4a result

**Implemented on 2026-10-20.** Phase 4 lands in two commits: 4a changes the framework
and converts every declaration in place, and 4b moves the application's specs into
`lib/api`. After 4a, the contract and the generated indices did not move.

- `Spec` has one builder per method, `contract`, `any`, `contracts`, `check_unique`,
  and `reformat`. The builders keep today's optional arguments, including
  `?max_body_bytes`, so a declaration still states everything about its operation.
  `Spec.no_body` abbreviates the `get`/`delete` shape.
- `Endpoint.implement` is the only way to build an endpoint. `Endpoint.get`,
  `post`, `put`, `patch`, `delete`, and the `handler`/`body_handler` types are gone.
  The type-safety test now pins that the method builders are gone.
- **Security is checked where the endpoint is built, not by a mode index.**
  `Authentication.Security` is the documented half of a policy (`public`, `scheme`,
  `bearer`), and the policies are built from it, so the two agree by construction.
  `implement` raises `Invalid_argument` if the policy documents a different security
  than the spec. That is stronger than the planned mode index, because it also
  compares the scheme, but it is not a compile-time error. Every endpoint list is
  built by the contract tests, so `make check` catches a mismatch.
- `get` and `delete` specs have the `unit` body, so their handlers take `()` last;
  this was the Phase 0 amendment. The 33 GET and DELETE handler definitions in
  `lib/web` gained it.
- `Response.success` is `('output, 'wire) success`. `Route.reformat` and
  `Spec.reformat` parse a request's route inputs and print them back with no
  handler and no argument types, so 4b can check every application route generically.
- The four controllers, the health probes, and every framework test, example, and
  compiled document were converted mechanically to
  `Endpoint.implement ~auth (Spec.<meth> ~security:(Authentication.security auth) …
  route) handler`.
- `make trace` finds the handler as the first positional argument after the spec in
  an `Endpoint.implement` call, which also covers 4b's `Api.<name> ()` specs.
- **Tests:** the core suite checks the security mismatch and `reformat`, with no
  server linked.

#### Phase 4b result

**Implemented on 2026-10-20.** The contract and the generated indices did not move.

- **`lib/api` (`orest_api`) holds the wire contract:**
  - the four DTO modules, moved from `lib/web`;
  - four spec modules (`Account_api`, `Api_key_api`, `Registry_api`,
    `Workspace_api`) with 55 specs, each a `unit ->` function declared that way in its
    `.mli`, with its summary as the doc comment;
  - `Api_security.bearer`, the documented scheme;
  - `Api_specs.all`.

  The route parameters, prefixes, query decoders, tags, and response helpers moved
  with the specs. `Registry_api` exports `list_params`, which its handler reads.
- **Amendment:** `lib/api` also depends on `orest_application`, not only on the core,
  the domain, and DTO support. The DTOs validate into application input types
  (`Entry_service.create_input`) and contramap from application views, and the specs
  carry those codecs. The application layer is pure, so a client still links no
  server and no adapter. A new `Api` zone in `make architecture-rules` states what
  `lib/api` may depend on, and `orest_api`, like `orest_web`, may not list `dream`.
- Controllers now only implement:
  `Endpoint.implement ~auth (Registry_api.get_project_registry_entry ()) p_get`.
- `App.contracts` builds the contract from `Health.specs () @ Api_specs.all ()`. The
  OpenAPI export, the route, schema, and error indices, the contract and convention
  checks, the trace, the mock server, and the client generator all read it.
- **Amendment:** `Harness.contract_endpoints` is not deleted. It remains for one test,
  which pins that the specs' contract equals the served endpoints' contract, so a
  spec missing from `Api_specs.all` fails `make check`.
- **Amendment (2026-11-10):** `Api_specs.all` is no longer written by hand. A dune rule
  generates `api_specs.ml` from the `unit ->` declarations in the `*_api.mli` files
  (`scripts/api_specs_gen.ml`). The pinning test stays: it now catches a declared spec
  that no controller implements.
- `make trace` prints the spec's `file:line` and the controller's `implement` line,
  and the route index's Source column now points at the specs. The conventions check
  places `*_dto` and `*_api` modules under `lib/api` and `*_controller` modules under
  `lib/web`.
- **Tests:** `test/api_routes_test.ml` reformats every one of the 57 specs from
  canonical samples of its path parameters and query inputs, and expects the samples
  back; a parameter with no sample fails the test. This closes the gap left open by
  Phases 2 and 3a: every application codec is now checked at its call site. A
  hand-made mutant (a tag printer that appends a character) failed it.

### Phase 5 — The client interpreter

1. Add `orest-web.client`, whose `Client.call client spec` returns the curried
   function. Specifically:
   - `Route.format` renders the path and the query string (through each query
     decoder's getters), and `Api_codec.Request.encode` renders the body;
   - success responses decode to `'wire`;
   - error bodies decode to
     `Client.error = Api of { status; code; message; details } | Transport of … | Decode of …`.
   - It reuses `Api_client`'s transports: in-process Dream and `orest-web-client-unix`.
2. Port the integration-test helpers to typed calls over the in-process transport,
   starting with one feature suite. The raw-JSON assertions that remain are those that
   test the wire format itself.
3. Following one way per concept, delete:
   - `support/client_generator`;
   - `scripts/generate_client.ml`;
   - `make client-ocaml`;
   - the string-keyed `Api_client.call*` API.

   Rewrite [ocaml-client.md](../product/ocaml-client.md). The TypeScript client is
   unchanged: it is still generated from the OpenAPI document.

#### Phase 5 result

**Implemented on 2026-10-20.** The contract and the generated indices did not move.

- `orest-web.client` (`Orest_web_client.Client`): `make ?token ?headers ~transport
  ~base_url` and `call client spec`, which returns the handler's argument types minus
  the context. Supporting it:
  - `Response.Internal.decode` reads a success body back to its wire value;
  - `Route.render` turns a target into a request URI, percent-encoding the query the
    same way as the path, so encoding lives in one place;
  - the token goes, in the documented scheme, only to operations that document one.
- **Errors:** `Client.error` is `Status { status; code; message; body } | Transport |
  Invalid_response`. `details` is not parsed; `body` keeps the whole answer instead,
  because another error policy's body need not have the default shape.
- **`Api_client` is now only the transport types** (`request`, `response`,
  `transport`).
  - The contract-level calls are gone: `make`, `call`, `call_json`, `call_decode`,
    `call_unit`, `json_decoder`, and the error type.
  - `dream_transport` moved to `Orest_web_runtime.Dream_adapter.transport`, so
    `api_client` no longer depends on Dream. Layer rules now forbid `dream` in
    `api_client` and `orest_web_client`.
  - `otel_telemetry` used only the types and is unchanged.
- **Deleted:** `support/client_generator` and its test, `scripts/generate_client.ml`,
  `make client-ocaml`, and the `client/ocaml/` ignore entry. The TypeScript client and
  `scripts/generate_client.sh` are unchanged.
- **Contract checking for typed calls:** `Conformance.transport` wraps any transport
  with the request and response checks `Conformance.send` makes. `Harness.client`
  uses it, so a test's typed calls are checked against the contract like its raw
  requests are.
- `Account_dto`'s request records are concrete in its interface, so a client builds
  them.
- **The caller:** `test/api_key_test.ml` now uses typed calls throughout. The one raw
  check left reads the listing body to prove it never carries the secret, which is a
  property of the wire form a codec would hide. The other feature suites still send
  raw requests; porting them is optional, not part of this plan.
- **Tests:** `orest-web/test/client_test.ml` covers the following over the in-process
  transport:
  - path and query arguments, including a segment with `/`, `?`, and a space;
  - a body, a `201`, and a `204`;
  - `Status` errors with the default body's code;
  - a body the codec rejects;
  - a transport failure;
  - the token sent only where documented.

  The network transport's test now drives the transport directly.

### Not in this plan

Each of these becomes possible once Phase 1 has landed, and each needs its own record:

- a second server interpreter (for example httpun-eio);
- an Eio direct-style effect in place of Lwt;
- moving `orest-web` and its framework support libraries to their own repository.

## Alternatives

- **Option A: context-first handlers with a fixed result type.** The handler becomes
  `ctx -> path… -> body -> params -> 'out App_effect.t`. The spec's route then has one
  fixed `'r`, a spec is a plain value, and the client's type is exactly the handler's
  type minus the context. It was rejected as the default because it requires the client
  and server to share the output type *and* the error type. That means:
  - `contramap` moves into every handler (about 13 sites);
  - client errors must be decoded back into `App_error.t`;
  - the argument order that ADR 0003 chose is reversed in all 55 handlers.

  Phase 0 built it beside Option B. It had the clearer types and error messages, but it
  confirmed all three costs, plus a domain encoder for every request body. See
  [Phase 0 result](#phase-0-result).
- **Keep Dream and add only a client interpreter.** A client needs the typed spec and
  the bidirectional codecs (Phases 2–5) whether or not Phase 1 happens. Skipping Phase 1
  saves the smallest phase and keeps the one that blocks every other server and the
  in-process test interpreter.
- **Abstract over the server with a functor (`Make (Server : SERVER)`).** This was
  rejected because it adds a module-level parameter to every user of the core in order
  to vary something that a plain request/response record already isolates. Tapir's
  interpreters are functions over a description, not functors over the description.
- **Keep generating the OCaml client, but from specs.** This was rejected because
  generation exists only because the typed description was erased. Once the spec is a
  value, a generated facade is a second way to make the same call.

## Consequences

**Easier:**
- The core can be tested without a server.
- The OpenAPI document and indices are built without wiring services.
- An OCaml consumer gets a typed call by linking `lib/api`.
- Adding another server means writing one adapter.

**Harder:**
- Every codec author writes the inverse.
- Request decoders carry a getter per field.
- Endpoint declarations live in two places: the spec and its implementation. The
  review tools in Phase 4 exist so that a reader still finds both from one link.

**This record is wrong if:**
- Phase 0 shows that neither option keeps handlers readable; or
- no OCaml consumer besides the tests ever appears. In that case Phase 5's deletions
  stand, but its typed client serves only the test suite, and Phases 3–5 should be
  re-argued against ADR 0003.

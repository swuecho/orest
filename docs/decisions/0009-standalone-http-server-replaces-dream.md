# 0009 — Standalone HTTP server over `cohttp-lwt-unix` replaces Dream

**Status: implemented (2026-11-28).**

## Context

[ADR 0004](0004-transport-neutral-core-and-interpreters.md) moved the typed-endpoint
core (`orest-web`) onto its own transport-neutral `Http.request` and `Http.response`
types so that the core no longer depends on Dream. Only `orest-web.runtime`,
`orest-web.testing`, `orest-web.tools`, and `lib/app` still link Dream.

Across those libraries, `orest` uses none of Dream's web-framework features (TLS,
WebSockets, GraphQL, sessions, cookies, CSRF, SQL pools, templates, static files, or
multipart parsing — TLS is terminated by Caddy and multipart parsing lives in
`Orest_web.Form_data`). What `orest` actually uses from Dream reduces to:

- `Dream.serve ~interface ~port ~stop handler` with pull-stream request bodies and
  flushed chunked/SSE response streaming;
- `Dream.request`, `Dream.response`, `Dream.handler`, `Dream.middleware`, headers,
  query parsing, client peer address, and extensible per-request fields;
- flat path routing (`:param` and `/**` wildcards);
- four small helpers (`Dream.test`, `Dream.html_escape`, `Dream.to_form_urlencoded`,
  and `Dream.error`/`Dream.warning`).

Keeping Dream for that subset carries two costs:

1. **Dependency weight.** Dream pulls a large transitive graph (`h2`, `ssl`, `libev`,
   `graphql_parser`, `lambdasoup`, `markup`, `multipart_form`, `dream-pure`, and
   associated C libraries) into opam solves and static musl builds even though those
   features are unused.
2. **Duplicate HTTP representation.** `orest-web.runtime` maintains two HTTP models:
   all 11 middleware modules operate on `Dream.request`/`Dream.response`, while
   `Endpoint`, `Error_policy`, `Response`, and `Route` operate on `Orest_web.Http`,
   with `Dream_adapter` translating between them on every request.

## Decision

Remove `dream` completely by unifying the runtime onto `Orest_web.Http` and isolating
the HTTP/1.1 wire server in a small, standalone in-tree package backed by
`cohttp-lwt-unix`.

### 1. Standalone in-tree server package: `orest-http-cohttp`

Create a standalone opam package in-tree (`support/orest_http_cohttp/`,
`orest-http-cohttp.opam`) with one responsibility: serving an HTTP/1.1 handler over
`cohttp-lwt-unix`.

```ocaml
(* support/orest_http_cohttp/orest_http_cohttp.mli *)
val serve :
  ?reuse_port:bool ->
  interface:string ->
  port:int ->
  stop:unit Lwt.t ->
  (Orest_web.Http.request -> Orest_web.Http.response Lwt.t) ->
  unit Lwt.t
```

It owns:

- TCP listening on `interface:port` (binding explicitly to `interface`, not wildcard),
  optional `Unix.SO_REUSEPORT` (`~reuse_port:true`, default `false`) for multi-process
  multi-core scaling on Linux, and graceful listener shutdown when `stop` resolves;
- extracting the peer address (`ip:port`) from the Conduit flow into `Http.client`;
- bridging `Cohttp_lwt.Body.to_stream` to `Http.body` (`read`/`close`);
- writing buffered responses (`Http.response.body`) via `Cohttp_lwt.Body.of_string`
  and streamed/SSE responses (`Http.response.stream`) via an `Lwt_stream` fed by the
  producer, ending cleanly when the client disconnects;
- keeping `cohttp-lwt-unix` (and `conduit-lwt-unix`) confined to this single package
  so no other library in the repository sees Cohttp types.

Multi-core scaling uses `N` independent OS processes bound to the same `interface:port`
with `~reuse_port:true` (spawned before `Lwt_main.run` and before opening database
pools, or managed as separate systemd instances) so Caddy continues to proxy to a
single upstream address while the Linux kernel distributes connections across cores
without a `fork()`-after-Lwt/libpq hazard.

Keeping the package in-tree with its own `.opam` file lets `make verify` test it
end-to-end while keeping the option open to extract it to a separate repository later
(as with `qb`).

### 2. Unify `orest-web` and `orest-web.runtime` on `Orest_web.Http`

Eliminate the second HTTP representation so every layer — core, runtime middleware,
testing harness, and application middleware — speaks `Orest_web.Http`:

- **Handler and middleware types** in `Orest_web.Http`:
  `type handler = request -> response Lwt.t` and
  `type middleware = handler -> handler`.
- **Per-request extensible fields** (`Http.Field`): a small typed heterogeneous map
  attached to each `Http.request` for middleware-to-middleware metadata
  (`Endpoint_operation`, `Request_trace`). Because an inner matched handler sets
  `Endpoint_operation` and an outer middleware (`Request_telemetry`) reads it after
  `inner request` returns, the field store on a request is mutable per-request (like
  `Dream.set_field`), while response transforms remain pure.
- **Functional response transforms** on `Http.response`: `with_header`, `add_header`,
  `with_body`, `with_status`, `headers` (case-insensitive multi-value lookup), and
  `is_streamed` (`Option.is_some response.stream`, replacing `Dream_adapter.streamed`).
- **In-process execution** (`Http.test` / `Http_harness`): runs any `Http.handler`
  directly without linking any HTTP server.

### 3. Replace Dream's router in `orest-web.runtime`

Replace `Dream.router`, `Dream.get`/`post`/…, `Dream.param`, and `Router.fallback_routes`
with a small segment router (~100 lines) in `orest-web.runtime` over `Http.handler`:

- supports literal segments, `:param` captures (written onto `Http.request` path
  parameters), and `/**` trailing wildcards;
- handles `HEAD` → `GET` dispatch (with body stripping), `405 Method Not Allowed` with
  the `Allow` header, and `404 Not Found` natively in one lookup instead of generating
  synthetic fallback routes per path;
- preserves duplicate-route rejection (`Endpoint.check_unique`).

### 4. Replace remaining Dream utilities and logging

- Delete `Dream_adapter` (endpoint compilation and `transport` move directly onto
  `Http.handler`; `limit_json_body` and `idempotency_store` become plain `Http.middleware`
  setting the corresponding fields on `Http.request`).
- Replace the two `Dream.error`/`Dream.warning` calls with `Logs`, and ensure
  `Server.run` installs a default `Logs` reporter when none is configured (Dream
  previously installed one implicitly).
- Replace `Dream.html_escape` (one call in `orest-web/runtime/api_docs.ml`) and
  `Dream.to_form_urlencoded` with small self-contained helpers.
- Update `scripts/architecture_map.ml` so `cohttp-lwt-unix` is forbidden in
  `orest_web`, `orest_api`, `orest_web_client`, `orest_web_testing`, and `api_client`,
  and drop `dream` from `orest-web.opam`, `orest.opam`, and the `Dockerfile`.

## Plan

Every phase keeps `make verify` green and leaves `contract/baseline.json` unchanged:

1. **Phase 1 — `Orest_web.Http` extensions and `orest-http-cohttp` package.**
   Add `handler`, `middleware`, `Field`, functional response helpers, and query
   parsing to `Http`. Implement `support/orest_http_cohttp/` with `orest-http-cohttp.opam`
   and unit/integration tests covering TCP binding to `interface:port`, `SO_REUSEPORT`
   multi-socket binding, keep-alive, request body streaming and size limits,
   chunked/SSE response streaming, client disconnect cleanup, peer address extraction,
   and `~stop` shutdown.
2. **Phase 2 — Router and runtime middleware migration.**
   Implement the `Http`-based router in `orest-web.runtime`. Migrate all runtime
   middleware (`Server_shutdown`, `Request_id`, `Request_telemetry`, `Request_trace`,
   `Endpoint_operation`, `Cors`, `Security_headers`, `Request_log`, `Compression`,
   `Conditional_get`, `Request_deadline`, `Rate_limit`), `Api_docs`, `Contract_mock`,
   and `Server` from `Dream` to `Http` + `Orest_http_cohttp.serve`. Delete
   `Dream_adapter`.
3. **Phase 3 — Testing, tools, app, and dependency cleanup.**
   Migrate `orest-web/testing/` (`Http_harness`, `Conformance`), `orest-web/tools/`,
   `lib/app/app.ml`, `starter/`, and test suites to `Http.handler`. Remove `dream` from
   all `dune` files, `orest-web.opam`, `orest.opam`, and `Dockerfile`; update
   `scripts/architecture_map.ml` rules and regenerate maps via `make fix`.

## Alternatives

- **Keep Dream.** Lowest short-term effort, but preserves the duplicate HTTP
  representation in `orest-web.runtime` and the unused transitive dependency tree
  (`h2`, `ssl`, `libev`, `graphql_parser`, `lambdasoup`, `multipart_form`).
- **Wrap `httpun-lwt-unix` instead of `cohttp-lwt-unix`.** Lighter dependency tree
  than `cohttp-lwt-unix` (no `conduit-lwt-unix`) and higher raw throughput, but
  `httpun` is in low-activity maintenance mode whereas `cohttp` is actively maintained
  by the Mirage/OCaml Labs ecosystem and offers a clear `cohttp-eio` path later.
  Because `orest-http-cohttp` isolates the wire engine behind one `serve` function,
  swapping to `httpun-lwt-unix` or `cohttp-eio` later remains a single-module change.
- **Write a pure `lwt.unix` HTTP/1.1 server from scratch.** Zero extra dependencies,
  but puts RFC 9112 framing, chunked encoding, keep-alive, and request-smuggling
  edge cases on `orest` to maintain.
- **Build a standalone Dream-compatible mini-framework and keep `Dream_adapter`.**
  Smaller diff in `orest-web.runtime`, but keeps two HTTP request/response types in
  the codebase against the "one way per concept" invariant.
- **Migrate to single-process multi-domain Eio (`cohttp-eio`) now.** Would use all
  cores in one process, but requires migrating `App_effect`, `orest-web`, `qb-lwt` →
  `qb-eio`, `caqti-lwt` → `caqti-eio`, and making runtime stores domain-safe.
  Multi-process `SO_REUSEPORT` uses all cores today without changing the concurrency
  runtime, and `cohttp-eio` remains a future option.

## Consequences

**Easier:**
- One HTTP request/response type across core, middleware, router, tests, and app.
- In-process tests (`orest-web.testing`, `test/`) link no HTTP server at all.
- Swapping the HTTP wire engine (for example to `cohttp-eio` or a pure HTTP/1.1
  server) touches only `support/orest_http_cohttp/`.
- Multi-core scaling on Linux via `~reuse_port:true` without changing Caddy's single
  upstream or migrating off Lwt.
- Smaller dependency graph and static binary build without Dream's unused sub-ecosystems.

**Harder:**
- All 11 runtime middleware modules and their tests must be migrated in Phase 2.
- `cohttp-lwt-unix` still pulls in `conduit-lwt-unix`; verifying exact `interface`
  binding, `SO_REUSEPORT`, and SSE chunk flushing behavior must be pinned by real
  socket tests in Phase 1.
- Under `SO_REUSEPORT` multi-worker deployments, each worker owns its own DB pool
  (`total_conns = workers × pool_size`) and in-memory `Rate_limit` buckets; idempotency
  must use the shared `Orest_qb.Idempotency_store` rather than `Idempotency.memory ()`.
  Kernel load balancing over `SO_REUSEPORT` is Linux-specific (macOS allows binding
  but does not balance evenly across sockets).
- `Server.run` must explicitly install a `Logs` reporter so infrastructure failure
  logs keep printing without Dream's runtime initialization.

**This record is wrong if:**
- `cohttp-lwt-unix` cannot flush SSE chunks incrementally or bind to a specific
  `interface` cleanly without workarounds; in that case `orest-http-cohttp` should
  be replaced with an `httpun-lwt-unix` backend behind the same `serve` signature.

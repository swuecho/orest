# 0008 — Streams, HTTP caching, cursor pagination, and idempotency keys

Date: 2026-11-22

## Context

The framework answered every request with a complete body, sent no validators, never
compressed, paged with `LIMIT`/`OFFSET` by hand, and left retries of a `POST` to
chance. Each is standard in the frameworks an API is compared with (FastAPI, NestJS,
Phoenix, Rails), and each touches a different layer: the response type, the server
stack, the contract, and request handling.

## Decision

- **Streams.** `Http.response` gains `stream : Http.stream option`, a body written as
  it is produced; `Http.stream` builds one and the Dream adapter flushes each write.
  `Response.events` builds a Server-Sent Events success from an `Sse.t` producer, with
  keep-alive comments, documented as `text/event-stream`.
- **ETags and compression** are runtime middleware (`Conditional_get`, `Compression`)
  that `Server.handler` installs by default, outermost after logging. The tag is a
  digest of the uncompressed body; a compressed body's tag carries `-gzip` inside its
  quotes, and the comparison ignores it. A streamed response is marked by the adapter
  and never read or buffered.
- **Cursor pagination** is a core module, `Page`: base64url JSON cursors over a typed
  key, `cursor`/`limit` query inputs, and a `{items, next_cursor}` envelope added to
  `Api_codec.Response` (only that module can build a codec whose wire type differs
  from its domain type).
- **Idempotency keys** are declared per operation (`Spec.post ~idempotent:true`), which
  documents the header, and applied by `Endpoint.implement`, which reads the body once
  to fingerprint the request. The store is the server's, handed to each request like
  the body limit: in memory by default, or shared (`Orest_qb.Idempotency_store`).

## Alternatives

- **A separate streaming response type.** It would have split `Endpoint.handle` in two;
  an optional stream on the one response type keeps every middleware and interpreter
  unchanged except the two that read bodies.
- **Opt-in ETags.** Off by default, most APIs would never get revalidation; the cost is
  one digest per successful `GET`, and `~etag:false` remains.
- **Offset pagination helpers.** Simpler, but deep pages slow down and rows shift
  between pages as data changes, which is the reason to page by key.
- **Idempotency as server-wide middleware.** It would apply to operations that never
  documented the header, and could not use the endpoint's error policy for its `409`
  and `422`.

## Consequences

- A response built as a record literal must now name `stream`; the constructors in
  `Http` are the intended way to build one.
- Every `200` to a `GET` carries an `ETag`, and responses carry `Vary: Accept-Encoding`.
- An idempotent operation reads its body before the handler runs, under the same limit.
- The in-memory idempotency store is per process: deploy more than one instance with a
  shared store, or a retry that reaches another instance runs again.

# Decisions

Short, dated records of a choice that a reader would otherwise have to reconstruct from
the code: why this mechanism, why not the obvious alternative, and what would make it
change. One file per decision, named `NNNN-short-title.md`. The record is for the
reviewer, not the author: keep it to the context, the decision, and the consequences.

The existing product documents (`docs/product/`) are the durable reference; add a
decision record when a change picks one direction and rejects another.

## Records

- [0001 — Reviewer tooling: mutation on OCaml 5.3 in a devcontainer](0001-reviewer-tooling-ocaml-version.md)
- [0002 — A source-linked handler → service → SQL trace](0002-handler-to-sql-trace.md)
- [0003 — Framework scope: ergonomics first](0003-framework-scope-ergonomics-first.md)
  (amended by 0005)
- [0004 — A transport-neutral core with interpreters](0004-transport-neutral-core-and-interpreters.md)
  (amended by 0006)
- [0005 — Server-rendered applications](0005-server-rendered-applications.md)
- [0006 — Deferred endpoints, and one command line per tool](0006-deferred-endpoints-and-one-tool-command-line.md)
- [0007 — qb replaces sqlc-ocaml and migra](0007-qb-replaces-sqlc.md)
- [0008 — Streams, HTTP caching, cursor pagination, and idempotency keys](0008-streams-caching-pagination-idempotency.md)
- [0009 — Standalone HTTP server over `cohttp-lwt-unix` replaces Dream](0009-standalone-http-server-replaces-dream.md)
- [0010 — One `[@check]` attribute, in a syntax borrowed from ArkType](0010-check-attribute-after-arktype.md)

## Template

```markdown
# NNNN — Title

## Context

What forced a choice. The constraints, and what is already in place.

## Decision

What was chosen, in the present tense.

## Alternatives

What was rejected, and the reason. This is the part a reader cannot recover later.

## Consequences

What becomes easier, what becomes harder, and what would make this wrong.
```

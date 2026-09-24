<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Make query and header inputs route arguments

Stacked on the framework usability pull request; review that one first.

## What changed

A `Request_decoder.t` now joins the route with `Route.( /? )`. It occupies no path
segment, and its value is one more route argument, applied in route order like a
path parameter's:

```ocaml
Api.get
  (project Route.(root / "entries" /: entry_id / "resolve" /? resolve_request))
  (fun project id tag actor -> service.resolve ~actor ~project_id:project id tag)

Api.get (project Route.(root /: entry_id)) (fun project id actor -> ...)
```

Builders lose `?request`, handler types lose their `'request` parameter, and
`Request_decoder` loses `decode_lazy` and `no_input`. An endpoint without inputs
has no argument for them. The argument order is path parameters, inputs,
context, body.

## Why

Inputs were the handler's last argument, a `'request Lazy.t`, behind an optional
`~request` on every builder. The laziness let `~request` default to a decoder
with no value, but 53 of the 57 operations took a trailing `_` they never used,
and `Lazy.t` appeared in every arity error. A wrong handler is now reported as
`… expected of type int64 -> (unit, string) Endpoint.handler`.
[Decision 0004](docs/decisions/0004-route-level-inputs.md) records the
alternatives and supersedes that part of 0003.

## Contract and architecture

No contract change: 57 operations, the same parameters in the same order.
`contract/` and the architecture map are untouched.

## Verification

- `make check` and `make docs` pass.
- `Route.apply` still reports invalid path parameters and inputs together; the
  existing accumulation test now declares its query through `/?` and expects both
  errors.
- Authentication still runs before input decoding, and input decoding before the
  body is read; the two tests that pin that order were moved to `/?` and still pass.
- The type-safety test now pins that a `/?` decoder's type must match the handler's
  argument (`Type string is not compatible with type int64`).

## Notes for the reviewer

Most of the diff is mechanical: 53 handlers drop a trailing `_`. Those edits were
made by a compiler-driven script that removed only an ignored trailing argument
(`_` or `_name`) at the location of each error. The four registry endpoints with
inputs, the tests, the fixture, and the docs were migrated by hand.

`docs/learning/` is left as it was: those pages teach OCaml concepts, and their
endpoint sketches were already simplified before this change.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

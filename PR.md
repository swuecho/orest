<!-- Pull request description. Follows .github/pull_request_template.md. -->

# Endpoint scaffold: start from the named-local, minimal shape

## What changed

`make new-endpoint` now prints a handler as a named local function plus the endpoint
list element that references it, and it omits the `~summary` and `~description`
arguments that the framework already derives. The generated skeleton is only a printed
example; no endpoint, contract, or runtime behavior changes.

## Why

Writing an endpoint felt heavier than the DSL requires. We prototyped inlining every
handler as an anonymous `fun` at its declaration, which did remove the separate
forwarding block — but `scripts/trace.ml` discovers a handler by name and follows its
binding to the `service.<method>` call, so anonymous handlers forced a source parser
into the review tool for no net reduction in code. That direction was rejected.

The project already uses named local handlers (one per endpoint, defined with the
controller's other handlers before the endpoint list) in every controller. Keeping that
convention preserves `make trace` and its check unchanged. The scaffold was the last
place still teaching an inline, fully-annotated shape, so it now matches the convention
and the two defaults.

## Contract and architecture

No contract or architecture change — `make review` reports one file moved:

```text
## Change budget
  1 file(s) changed. 1 file changed, 22 insertions(+), 15 deletions(-)

## Review risks
  none

## Contract change
contract matches baseline.json (57 operations)
```

`scaffold.ml` is a tool that prints a skeleton; it is not part of the build or the
endpoint contract, so no generated artifact changes.

## Verification

- `make check`: contract, route index, schema index, error index, endpoint
  conventions, hygiene, architecture map, architecture rules, module map, docs graph,
  and trace all pass; the full test suite passes via `dune build @all @runtest`.
- `make new-endpoint name=getWidget` prints the new skeleton and nothing else changes.

Note: the `@fmt` step of `make check` fails on a clean `HEAD` in the current toolchain
on files this change does not touch — the committed tree disagrees with the pinned
`ocamlformat 0.29.0`. `scripts/scaffold.ml` is format-clean under that version. That
pre-existing failure is out of scope here.

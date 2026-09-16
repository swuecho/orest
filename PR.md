<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Unify the endpoint builders: one builder per method, response as a value

## What changed

The endpoint surface now has one builder per method and request-body shape: `get`,
`post_result`, `post`, `put`, `patch`, `delete`, and the `_optional` body variants.
Every builder takes a required `~response`, built by `Response.json` for a JSON body or
`Response.no_content` for an empty `204`. A body-less success is no longer a separate
family.

Removed: the `Endpoint.Json` and `Endpoint.No_content` modules, all five
`Controller.*_no_content` builders, the `Without_body_no_content` operation
constructor, and the `representation` / `json_output` / `empty_output` GADT indices.
`Response.success` is a private GADT so the compiler still refines the handler output
type while the smart constructors remain the only way to build one.

## Why

The same concept had three parallel spellings (`Json.*`, `No_content.*`,
`Controller.*` plus `*_no_content`), which is exactly the "alternative constructors that
do the same thing" that invariant 3 forbids. A `204` was a different builder rather than
a different response, so the interface declared the same method signatures about three
times and looked larger than the DSL actually is. Now a `204` endpoint reads like any
other and only changes the response value:

```ocaml
Api.delete
  (project Route.(root / "entries" /: entry_id))
  p_delete ~response:(Response.no_content ())
  ~summary:"Delete an entry" ~operation_id:"deleteProjectRegistryEntry";
```

One deliberate deviation from the original sketch: `post_result` remains. It is a `POST`
without a request body, which is orthogonal to the response representation, so unifying
responses cannot remove it.

## Contract and architecture

No contract or architecture change. `make review` reports
`contract matches baseline.json (57 operations)`, no generated index moved, and no
review risks. This is a behaviour-preserving refactor of the builder surface, not of the
pipeline; the contract is byte-identical.

`endpoint.mli` shrinks from 508 to 364 lines and the endpoint surface loses a net 165
lines. The internal design docs under `docs/learning`
and `docs/product` were updated to describe the three-index specification and the
private `Response.success` value; the frozen pre-GADT snapshot in
`docs/product/reference/endpoint_without_gadt.ml` is intentionally left as the
historical reference.

## Verification

- `make verify` (check + docs + check-client) passes.
- `make check`: contract/baseline, route index, schema index, error index, endpoint
  conventions, hygiene, architecture map and rules, module map, docs graph, and trace
  all pass; the full suite passes via `dune build @all @runtest`.
- The existing representation tests (`test_no_content_headers`, the group body/no-content
  test, and the client-generator fixture's `deleteEntry`) pass with only the builder name
  changed, so the `204` path is still exercised at runtime and documented as `204`.
- Compile-failure coverage in `endpoint_type_safety_test.ml` still proves the invariants,
  updated to the unified `Endpoint.get`.
- `make docs` builds the odoc reference without a broken link, and `make check-client`
  regenerates the TypeScript client, typechecks it, and builds the UI against the
  unchanged OpenAPI document.

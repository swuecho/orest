<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Endpoint scaffold: start from the named-local, minimal shape

## What changed

`make new-endpoint` now prints a handler as a named local function plus the endpoint
list element that references it, and it omits the `~summary` and `~description`
arguments that the framework already derives. CI additionally rewrites the pull request
body from this file on every push.

## Why

Writing an endpoint felt heavier than the DSL requires. We prototyped inlining every
handler as an anonymous `fun` at its declaration, which removed the separate forwarding
block — but `scripts/trace.ml` discovers a handler by name and follows its binding to
the `service.<method>` call, so anonymous handlers forced a source parser into the
review tool for no net reduction in code. That direction was rejected.

Every controller already uses named local handlers (one per endpoint, defined with the
controller's other handlers before the endpoint list). Keeping that convention leaves
`make trace` and its check unchanged. The scaffold was the last place still teaching an
inline, fully-annotated shape, so it now matches the convention and the two defaults.

The PR body is synced from `PR.md` so the description is reviewed in the diff next to
the code and cannot drift from it. The job only writes on `pull_request` from the same
repository; fork pull requests are skipped because `GITHUB_TOKEN` is read-only there.
It cannot re-trigger CI because the default `pull_request` activity types do not include
`edited`.

## Contract and architecture

No contract or architecture change. `make review` reports
`contract matches baseline.json (57 operations)`, and no generated index moved. The
branch touches `scripts/scaffold.ml` (a printed skeleton, not part of the build),
`.github/workflows/ci.yml` (workflow configuration), and this file. None of the three is
part of the application or its dependency map.

## Verification

- `make check`: contract, route index, schema index, error index, endpoint
  conventions, hygiene, architecture map, architecture rules, module map, docs graph,
  and trace all pass; the full test suite passes via `dune build @all @runtest`.
- `make new-endpoint name=getWidget` prints the new named-local skeleton.
- The `update-pr-body` job runs `gh pr edit --body-file PR.md` with
  `permissions: pull-requests: write` (which overrides the workflow-level `read-all`),
  guarded to same-repository pull requests.

Note: the `@fmt` step of `make check` fails on a clean `HEAD` in the current toolchain
on files this change does not touch — the committed tree disagrees with the pinned
`ocamlformat 0.29.0`. `scripts/scaffold.ml` is format-clean under that version. That
pre-existing failure is out of scope here.

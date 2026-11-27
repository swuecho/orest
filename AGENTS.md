# AGENTS.md

This repository is set up for a workflow where a model writes the code and a human
reads and verifies it. The optimizer is therefore **the human's review surface**, not
the author's typing speed: every change should be *provable by a check* or *legible as a
small diff*. Read this before changing anything.

## What the system is

An OCaml HTTP API (Dream, PostgreSQL) with a reusable typed-endpoint framework under
`orest-web/`. The endpoint DSL is the single source of truth: the OpenAPI document, the
human-readable route index, the contract baseline, the generated TypeScript client, and
the mock server are all derived from the same endpoint declarations. There is no
hand-maintained API description to drift.

## The one command

```sh
make check      # build, then every check: tests + format + packages + contract
                # + conventions + maps + layer rules + hygiene + docs graph + trace.
                # It runs them all and lists the ones that failed.
make verify     # check + docs + check-client: everything CI enforces
```

`make verify` is the guarantee. If it is green, CI is green. If you run only one thing,
run it. `make check` is the fast subset that needs no odoc or Node. Both need
PostgreSQL for the application tests: `docker compose up -d db`, or a `DATABASE_URL`
naming a server where the test user may create databases.

## Invariants

1. **Derived artifacts are never edited by hand.** `contract/routes.md`,
   `contract/schemas.md`, `contract/errors.md`, `contract/baseline.json`,
   `docs/product/architecture-map.md`, and `docs/product/module-map.md` are generated.
   Change the source, then regenerate, and let the
   diff show what changed: `make fix` regenerates the two maps and applies formatting,
   and `make contract-baseline` refreshes the contract files.
2. **Generated output is gitignored and deterministic.** `openapi.json` and
   `client/src/generated/` are build products. Do not commit them.
3. **One way per concept.** No alternative constructors that do the same thing, no
   second configuration path, no "just in case" variant. Delete the mechanism rather
   than document it.
4. **Dependencies point inward.** `lib/domain` knows nothing of delivery or persistence;
   the reusable framework under `orest-web/` and `support/` never imports an application
   library. `make architecture-rules` fails with the reason.
5. **Public interfaces are readable locally.** A module a human must read has an `.mli`
   with a leading doc comment (the module map is built from it). Controllers must have
   an `.mli`.
6. **Documentation is a graph.** Every page under `docs/` is reachable from an index and
   every relative link resolves (`make docs-check`, in `make check`). Current behavior
   belongs in `docs/product/`, a decision in `docs/decisions/`, and a superseded plan in
   `docs/history/`. Start reading at the
   [reading guide](docs/product/reading-guide.md) and the
   [glossary](docs/product/glossary.md).

## Commands

| Command | Purpose |
| --- | --- |
| `make check` | The fast guarantee (no odoc/Node; needs PostgreSQL). |
| `make verify` | The full guarantee, identical to CI. |
| `make fix` | Apply formatting and regenerate the architecture and module maps. |
| `make review` | The semantic delta of the working tree, for a reviewer. |
| `make routes` | The route index with `file:line` source links. |
| `make module-map` | One row per interface: its first doc line. |
| `make trace operation=<id>` | The handler → service → port → adapter → query chain. |
| `make repo-check` | The maps, layer rules, hygiene, and documentation graph in one run. |
| `make docs-check` | Fail on a broken documentation link or an unreachable page. |
| `make new-dto name=Widget` | Print a DTO skeleton to fill in. |
| `make new-endpoint name=getWidget` | Print an endpoint skeleton to fill in. |
| `make mutation` | Mutation testing in the devcontainer (needs mutaml/OCaml 5.3). |
| `make contract-baseline` | Rewrite the contract baseline after an intended change. |
| `make docs` | Build the odoc reference; broken doc links are fatal. |

## Golden path

**Add an endpoint.** Describe it as a spec in the feature's `lib/api/<feature>_api.ml`,
a `let <operation> () = Spec.<method> …` function with a lowerCamelCase `~operation_id`,
`~tags`, a `~summary` that is not just the derived one, and its `~security`. Declare it
in the `.mli` as `unit -> …`, and add it to the feature controller's `endpoints` with
`Endpoint.defer ~auth:Fun.id (<Feature>_api.<operation> ()) handler`, where the handler
takes the service as its first argument. Then run `make check`
(`make new-endpoint name=getWidget` prints both halves). The contract and the server are
both read from the controllers' lists, so the operation is in the contract, the route
index, and OpenAPI as soon as it is implemented; `make contract-baseline` only refreshes
the committed goldens.

**Add a DTO field or an id kind.** Follow `docs/product/dto-convention.md`. An identifier
needs `[@openapi.brand "<Kind>Id"]`; the value type is `Id.t`. A new id kind also needs
one line in `ui/src/api/ids.ts` (the hand-written nominal boundary) — see
`docs/product/typescript-client.md`. Add the field, run `make check`, and review the
contract delta with `make review`.

**Change the contract on purpose.** Run `make review` first to see the breaking/compatible
classification, then `make contract-baseline` and commit the diff. A breaking change must
be explained in the pull request.

**Add a migration.** Add an ordered, transactional SQL file under `db/migrations/`; never
edit an applied one. `test/integration/migrations.sh` applies, rolls back, and reapplies.

## Forbidden moves (enforced by `make check`)

- `Obj.magic`, `assert false`, `failwith` on a reachable path (opt out with a
  `hygiene: allow` comment so the exception is visible), suppressed warnings
  (`[@warning "-…"]`), `TODO`/`FIXME`, and skipped tests.
- Editing a generated file or committing `openapi.json`.
- A dependency that violates the layer rules.

## Reviewing

`make review` is the reviewer's assistant. It prints the change budget (files, lines,
which generated artifacts moved), **review-risk warnings** — implementation changed with
no test, a generated index moved without its source, or the reverse — the contract change
classified against the baseline at `HEAD`, the generated-index diffs, and (when Node is
present) whether the UI still typechecks after regenerating the client. Warnings are
informational. Set `SKIP_UI=1` to skip the client regeneration.

Read those first. Then read the `.mli` of each changed module and the tests that pin the
behaviour — the implementation is the least informative part. The tests are the
specification; if a test would still pass with the code deliberately broken, it is not
pinning anything (`make mutation` runs mutation testing in the devcontainer).

## Environment

CI pins OCaml 5.4 and Node 22; the client pins `@hey-api/openapi-ts` exactly. The
`Dockerfile` builds static Alpine/musl binaries (`--target artifacts`) and a minimal
runtime image (`--target runtime`) against `ocaml/opam:alpine-ocaml-5.4`. Keep these in
sync with the `.opam` files and `ui`/`client` lockfiles when you change a dependency.

The optional reviewer aid, `make mutation`, needs `mutaml`, which only installs on
OCaml 5.3. It is provided by the devcontainer in `.devcontainer/`; the host switch stays
on CI's 5.4. Coverage (`bisect_ppx`) is not wired. See
[the decision record](docs/decisions/0001-reviewer-tooling-ocaml-version.md).

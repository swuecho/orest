# AGENTS.md

This repository is set up for a workflow where a model writes the code and a human
reads and verifies it. The optimizer is therefore **the human's review surface**, not
the author's typing speed: every change should be *provable by a check* or *legible as a
small diff*. Read this before changing anything.

## What the system is

A reusable typed-endpoint HTTP framework for OCaml (`orest-web`, `orest-http-cohttp`,
`orest-web-client-unix`, `orest-web-otel`, `orest-web-qb`) under `orest-web/` and
`support/`, together with the PostgreSQL starter template under `starter/`.

## The one command

```sh
make check      # build, then every check: tests + format + packages
                # + maps + layer rules + hygiene + docs graph + quickstart.
                # It runs them all and lists the ones that failed.
make verify     # check + docs: everything CI enforces
```

`make verify` is the guarantee. If it is green, CI is green. `starter/` and
`orest-web-qb` tests need PostgreSQL: `docker compose up -d db`, or a `DATABASE_URL`
naming a server where the test user may create databases.

## Invariants

1. **Derived artifacts are never edited by hand.**
   `docs/product/architecture-map.md` and `docs/product/module-map.md` are generated.
   Change the source, then regenerate, and let the diff show what changed: `make fix`
   regenerates the two maps and applies formatting.
2. **One way per concept.** No alternative constructors that do the same thing, no
   second configuration path, no "just in case" variant. Delete the mechanism rather
   than document it.
3. **Dependencies point inward.** `orest-web` core runs endpoints over `Http` values
   only and never imports an HTTP server backend (`cohttp-lwt-unix` belongs to
   `orest_http_cohttp` alone). `make architecture-rules` fails with the reason.
4. **Public interfaces are readable locally.** Every public framework module has an
   `.mli` with a leading doc comment (the module map and `odoc` reference are built
   from it).
5. **Documentation is a graph.** Every page under `docs/` is reachable from an index and
   every relative link resolves (`make docs-check`, in `make check`). Current behavior
   belongs in `docs/product/`, a decision in `docs/decisions/`, and a superseded plan in
   `docs/history/`. Start reading at the
   [reading guide](docs/product/reading-guide.md) and the
   [glossary](docs/product/glossary.md).

## Commands

| Command | Purpose |
| --- | --- |
| `make check` | The fast guarantee (no odoc; needs PostgreSQL for `starter/` and `orest-web-qb`). |
| `make verify` | The full guarantee (`check` + `docs`), identical to CI. |
| `make fix` | Apply formatting and regenerate the architecture and module maps. |
| `make review` | The semantic delta of the working tree, for a reviewer. |
| `make test-framework` | Run only the in-memory HTTP framework tests (no PostgreSQL). |
| `make package-check` | Build and test all 5 framework opam packages on their own. |
| `make architecture` | Print the generated library dependency map. |
| `make architecture-rules` | Fail if a library depends on a forbidden dependency. |
| `make module-map` | One row per interface: its first doc line. |
| `make repo-check` | The maps, layer rules, hygiene, and documentation graph in one run. |
| `make docs-check` | Fail on a broken documentation link or an unreachable page. |
| `make docs-examples` | Compile and run the executable Markdown tutorials. |
| `make quickstart-check` | Build the `orest-web/README.md` quickstart verbatim. |
| `make new-dto name=Widget` | Print a DTO skeleton to fill in. |
| `make new-endpoint name=getWidget` | Print an endpoint skeleton to fill in. |
| `make mutation` | Mutation testing in the devcontainer (needs mutaml/OCaml 5.3). |
| `make docs` | Build the odoc reference; broken doc links are fatal. |

## Forbidden moves (enforced by `make check`)

- `Obj.magic`, `assert false`, `failwith` on a reachable path (opt out with a
  `hygiene: allow` comment so the exception is visible), suppressed warnings
  (`[@warning "-…"]`), `TODO`/`FIXME`, and skipped tests.
- Editing a generated map file by hand.
- A dependency that violates the architecture rules.

## Reviewing

`make review` prints the change budget (files, lines, which generated maps moved) and
**review-risk warnings** — implementation changed with no test, or a generated map moved
without its source.

Read those first. Then read the `.mli` of each changed module and the tests that pin the
behaviour — the implementation is the least informative part. The tests are the
specification; if a test would still pass with the code deliberately broken, it is not
pinning anything (`make mutation` runs mutation testing in the devcontainer).

## Environment

CI pins OCaml 5.4. Keep `.github/workflows/ci.yml` in sync with the `.opam` files when
changing a dependency.

The optional reviewer aid, `make mutation`, needs `mutaml`, which only installs on
OCaml 5.3. It is provided by the devcontainer in `.devcontainer/`; the host switch stays
on CI's 5.4. See
[the decision record](docs/decisions/0001-reviewer-tooling-ocaml-version.md).

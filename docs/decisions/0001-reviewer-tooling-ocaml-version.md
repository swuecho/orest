# Reviewer tooling: mutation on OCaml 5.3 in a devcontainer

## Context

The review workflow wants the tests to be accountable: a test that passes when the code
is deliberately broken is not pinning anything. The candidates are mutation testing
(`mutaml`) and coverage (`bisect_ppx`). Both require OCaml 5.3: installing either into
the host switch, which CI pins to OCaml 5.4, makes opam's solver downgrade the compiler
to 5.3.0 and, with it, `lwt` 6.1 → 5.10, `ppxlib` 0.38 → 0.35, and
`ppx_deriving_yojson` 3.10 → 3.9. `bisect_ppx` 2.8.3 is the newest release and requires
`ppxlib < 0.36`; `mutaml` requires `ppx_yojson_conv` at a release that predates 5.4.

## Decision

- **Mutation is wired.** `orest-web/dune` declares `(instrumentation (backend mutaml))`.
  That field is inert until `--instrument-with mutaml` is passed, so the normal OCaml 5.4
  build is unaffected. `make mutation` builds the framework tests with the backend and
  runs `mutaml-runner`; it refuses to run (with a pointer here) where `mutaml` is absent.
- **The tool is provided by `.devcontainer/`,** pinned to OCaml 5.3, so the aid is
  reproducible without touching the host switch or CI.
- **Coverage is not wired.** `bisect_ppx` needs the same single `(instrumentation ...)`
  slot that mutaml occupies — dune allows one backend per stanza — and it forces a
  `ppxlib` downgrade that would change the build under test. Its command is recorded
  below rather than exposed as a target that cannot run.

## Alternatives

- **Downgrade the host switch to 5.3.** Makes both tools work locally, but changes the
  compiler and core libraries under every other check, and diverges from CI. Rejected:
  the aid would silently change what it is measuring.
- **Install with `--ignore-constraints-on=ocaml`.** Keeps 5.4 but still downgrades
  `ppxlib`, `lwt`, and `ppx_deriving_yojson`. Rejected for the same reason.
- **Wire coverage instead of mutation on the framework.** Either is possible, but not
  both. Mutation answers the sharper question — *would this test notice?* — so it gets
  the slot. Coverage of a different library would be possible but arbitrary.

## Consequences

Mutation runs only in the devcontainer, whose compiler (5.3) differs from CI's (5.4).
When `mutaml` supports 5.4, install it into the host switch and run `make mutation`
directly. To use coverage instead, in the container, swap the backend:

```sh
# in .devcontainer/, after `opam install bisect_ppx`
# change orest-web/dune to (instrumentation (backend bisect_ppx))
dune runtest --instrument-with bisect_ppx --force
bisect-ppx-report html --build-dir _build
```

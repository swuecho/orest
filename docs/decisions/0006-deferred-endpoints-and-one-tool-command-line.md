# 0006 — Deferred endpoints, and one command line per tool

**Status: accepted (2026-11-10).** Amends
[ADR 0004](0004-transport-neutral-core-and-interpreters.md), which introduced
`Api_specs.all` and kept a test pinning it against the served endpoints.

## Context

Two lists described the application's operations. The contract tools read the specs
from `Api_specs.all`; the server served `App.endpoints`, built by the controllers once
they had a service. Nothing in the language tied the two together, so a test compared
them, and the test needed endpoints without a database, so the harness built them over
a connection pool that was never used. `Api_specs.all` itself was first written by hand
and then generated from the `.mli` files by a text scanner.

The tooling had the same shape of problem. Seven executables read the contract and six
more checked the repository, each with its own dune stanza, argument parsing, and copy
of the print/check/update logic. They all hard-coded this application, so the framework
did not ship them.

## Decision

**Deferred endpoints.** `Endpoint.defer spec ~auth handler` is `Endpoint.implement` with
the policy and the handler left as functions of what they close over. A controller's
`endpoints ()` is a list of these. `App.controllers` joins the four lists with
`Endpoint.contramap`; `App.specs` reads the specs out of that list and `App.endpoints`
binds the same list with `Endpoint.bind`. `Endpoint.implement` remains the one way an
endpoint comes to exist: `bind` calls it.

A handler takes its service as its first argument. That is the whole change to a
controller: the handlers were closures over `service` and are now functions of it.

**One command line per tool.** `Orest_web_tools.Cli.run` is the contract tooling for any
application: `check`, `update`, `openapi`, `mock`, `contract`, `routes`, `schemas`,
`errors`, `conventions`, plus the application's own commands (here, `trace`).
`scripts/repo_tool.ml` is this repository's checks, with the same `check` and `update`
pair. Both use `Command` for dispatch and `Golden` for a generated text and its
committed copy.

## Alternatives

- **Keep generating `Api_specs.all` from the `.mli` files.** It removed the hand-kept
  list but not the second list, the pinning test, or the unused connection pool, and it
  read source text to learn something the program already knows.
- **Build the endpoints over stub ports to read the contract.** The ports are records
  of functions; a stub for each needs a body that can never run, which the hygiene
  check forbids for good reason.
- **A single deferred type parameter, with a record of dependencies per controller.**
  It forces every handler to destructure a record. Two parameters let a handler take
  the service directly and let the common policy be `Fun.id`.
- **One executable for everything.** The repository checks would then link the
  application and could not run while it fails to build.

## Consequences

- The contract and the server cannot disagree, so the pinning test, the harness's
  contract-only endpoints, `Api_specs`, and its generator are deleted.
- A spec that no controller implements is no longer caught by a test, because it is in
  neither list. `trace --check` reports it instead, by reading the source.
- The security check of `Endpoint.implement` now runs at `bind`, which is still before
  the server accepts a request.
- Reading the contract links `orest_app` (and so the server library), where the
  `Api_specs` list linked only `orest_api`. No process is started and no port is called.
- `make check` builds first, then runs every step and lists the ones that failed.
- This would be wrong if a controller needed to choose its endpoints from its
  dependencies, since the list must exist before they do.

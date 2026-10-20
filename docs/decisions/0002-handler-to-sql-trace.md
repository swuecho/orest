# A source-linked handler → service → SQL trace

## Context

The generated indices answer "what endpoints exist" (`contract/routes.md`), "what is the
data shape" (`contract/schemas.md`), "what error does this produce" (`contract/errors.md`),
and "which file owns this module" (the module map). None answers the next question a
reviewer asks: for this operation, what happens between the request and the database?
Today it is reconstructed by hand — operation id → declaration in
`registry_controller.ml` → the handler → the `Entry_service` method → `Entry_port` →
`Postgres_entry_repository` → `Queries.*` → `db/queries.sql`.

That chain is already encoded in the source, by convention:

- the endpoint builder names its handler (`Api.get <route> <handler> ~operation_id:…`);
- the handler calls `service.<method>`;
- the controller's `endpoints` signature names the service module
  (`service : Entry_service.t`);
- the service's `create` signature names the ports it needs
  (`repository : Entry_port.t`);
- a port is implemented by the one infrastructure module whose `.mli` returns its type
  (`val create : Database.t -> Entry_port.t`);
- the adapter names the queries it runs (`Queries.CreateRegistryEntry.execute`);
- a query name is a `-- name: <Name>` in `db/queries.sql`.

Nothing new needs to be written down; the tooling can reconstruct the chain and check that
the conventions hold.

## Decision

Add `make trace <operation_id>` (`scripts/trace.ml`): a source-linked, on-demand
reconstruction of the chain, with **no new annotations**, plus `make trace-check` that
verifies the conventions the reconstruction relies on.

`make trace getProjectRegistryEntry` prints:

```
getProjectRegistryEntry  GET /api/projects/:project/registry/entries/:id
  route      lib/web/registry/registry_controller.ml
  handler    get
  calls      Entry_service.get
  service    lib/application/entry_service.ml
  ports      lib/ports/entry_port.ml, lib/ports/workspace_port.ml
  adapters   lib/infrastructure/postgres_entry_repository.ml, …
  queries    CreateRegistryEntry, GetRegistryEntry, …
  sql        db/queries.sql
```

`make trace-check` (in `make check`) enforces:

1. every operation whose `lib/api` spec a feature controller implements resolves to the
   handler passed after that spec (an endpoint
   served directly from the authenticated context, such as `getCurrentUser`, has no
   service call and the trace says so);
2. every `service.<method>` a handler calls exists in the service module;
3. every port a service names in its `create` signature is implemented by exactly one
   infrastructure module;
4. every `Queries.<Name>` an adapter references has a `-- name: <Name>` in
   `db/queries.sql`.

## Alternatives

- **An explicit `~uses:"Entry_service.get"` on every endpoint.** Exact, but it duplicates
  what the handler body already says and drifts from it; rejected.
- **A compiler or merlin call graph.** Exact and transitive, but a heavy, non-portable
  toolchain in a project whose other review tooling is a few hundred lines of OCaml that
  run in `make check`; rejected.
- **A hand-written trace document.** Drifts immediately; rejected.
- **A committed `contract/trace.md` golden of every chain.** Large, and it would churn on
  every source move; the convention check plus on-demand printing gives the same
  confidence without the churn; rejected.
- **A full transitive call graph by source analysis.** Precise, but fragile, and the
  question is answered by the direct service call plus the module chain — the reviewer
  reads the service method for the rest; rejected.

## Consequences

The chain is approximate by construction: it reports the handler's direct service call and
the module chain, not every transitive path (a helper the handler reaches indirectly is not
followed). It depends on the conventions above, which `trace-check` enforces, so a rename
that breaks the chain fails the build instead of printing a wrong answer. Source links are
printed on demand and never checked, so an unrelated edit above a declaration cannot make
the trace stale.

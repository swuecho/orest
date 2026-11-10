# Reading guide

Six generated indices make most questions answerable without tracing code. Start with
the one that matches the question, then follow it to the file it names.

| Question | Read |
| --- | --- |
| What endpoints exist, and where is each declared? | [`contract/routes.md`](../../contract/routes.md) (`make routes` adds `file:line`) |
| What does a request or response body look like? | [`contract/schemas.md`](../../contract/schemas.md) (`make schemas`) |
| What error code does this failure produce? | [`contract/errors.md`](../../contract/errors.md) (`make errors`) |
| Which library may depend on which? | [Architecture map](architecture-map.md) (`make architecture`) |
| Which file owns this module? | [Module map](module-map.md) (`make module-map`) |
| What changed on this branch, and what should I check? | `make review` |

Read the GitHub diff, then the `.mli` of each changed module, then the tests that pin the
behaviour. The implementation is the least informative part; the interface and the tests
are the specification.

## Trace one request

`make trace operation=getProjectRegistryEntry` reconstructs the chain from the source:

```text
getProjectRegistryEntry  GET /api/projects/:project/entries/:id
  route      lib/web/registry/registry_controller.ml:262
  handler    p_get (lib/web/registry/registry_controller.ml:137)
  calls      Entry_service.get
  service    lib/application/entry_service.ml
  ports      Entry_port.find, Entry_port.list_versions, …
  adapters   lib/infrastructure/postgres_entry_repository.ml, …
  queries    GetRegistryEntry, ListRegistryEntryVersions, …
  sql        db/queries/entries.sql, db/queries/workspaces.sql
```

The conventions it relies on are recorded in
[the trace decision record](../decisions/0002-handler-to-sql-trace.md). The steps below
name what each line points at.

`getProjectRegistryEntry` (`GET /api/projects/:project/registry/entries/:id`) crosses the
whole stack. This is the path, in order.

1. **Contract.** [`contract/routes.md`](../../contract/routes.md) lists the operation with
   its method, path, auth, parameters, and success status. `make routes` prints the same
   row with the declaration's `file:line`.
2. **Declaration.** `lib/api/registry_api.ml` describes the operation as a spec: its
   `~tags`, documented `~security`, typed `Route` value, and `Response.json` success.
   `lib/web/registry/registry_controller.ml` implements it with `Endpoint.defer`
   (with its `~auth`) and the handler, which `App` binds to the service. Read the interfaces first: `registry_api.mli`
   lists every spec's type, and `registry_controller.mli` the endpoint list.
3. **Wire shape.** `lib/api/registry_dto.ml` defines the request and response
   types with `[@@deriving …]` codecs; [`contract/schemas.md`](../../contract/schemas.md)
   indexes their fields.
4. **Use case.** The handler calls `Entry_service` (`lib/application/entry_service.ml`),
   which takes the acting user, the project, and validated input, and enforces the
   capability matrix.
5. **Outbound interface.** `lib/ports/entry_port.mli` is the interface the application
   requires; it knows nothing of SQL or HTTP.
6. **Adapter.** `lib/infrastructure/postgres_entry_repository.ml` implements the port over
   the generated `Queries` module; its entry queries are in
   `lib/infrastructure/queries_entries.ml`, generated from `db/queries/entries.sql`. Row
   decoding is described in [Database decoding combinators](database-decoding-combinators.md).
7. **Composition.** `lib/app/app.ml` concatenates the controllers into one handler;
   `orest-web/runtime/server.ml` runs the middleware stack and the socket.
8. **Failure.** An expected failure is an `App_error.t`; its status and code are in
   [`contract/errors.md`](../../contract/errors.md), and the model is in
   [Structured application error model](structured-error-model.md).

The signed integer ids on the wire and the opaque domain ids are described in
[Opaque domain types](opaque-domain-types.md) and [DTO convention](dto-convention.md).

## Where to start by task

- **Add or change an endpoint:** [Endpoint combinator pattern](endpoint-combinator-pattern.md),
  then `make new-endpoint name=<operationId>`.
- **Learn with a running example:** [Executable endpoint tutorial](type-indexed-endpoint-tutorial.md),
  checked with `make docs-examples` (also part of `make check`).
- **Add a DTO field or an id kind:** [DTO convention](dto-convention.md), then
  `make new-dto name=<Name>`.
- **Work on the framework itself:** [`orest-web/README.md`](../../orest-web/README.md).
- **Work on the UI:** [Generated TypeScript client](typescript-client.md) and
  [Frontend data layer](frontend-data-layer.md).
- **Operate the service:** [Setup](setup.md) and
  [Request deadlines and telemetry](observability-and-deadlines.md).

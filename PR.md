<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Add transaction scopes and derived persistence boundaries

## What changed

Four derivations and one port move repeated boundary mechanics into one place:

- `request_codec` now enforces the same `openapi.*` field constraints that describe the
  contract, before the explicit `~validate` domain conversion. Supported keywords are
  `minLength`/`maxLength`, `enum`, `min`/`max`, and `minItems`/`maxItems`; errors
  accumulate across fields and render as the normal `422`. Constraints on unsupported
  types, inverted bounds, and `pattern` are PPX errors.
- `patch` derives a partial DTO from an editable-field record: a nullable source field
  becomes `Json_field.t` and keeps omitted/`null`/value apart, a non-nullable one becomes
  `option` and rejects explicit `null`. Wire names and field constraints carry over, and
  the source record must contain only editable fields.
- `stored_row` is an expression extension that expands an explicit record mapping into
  fail-fast `Stored_value` parsing. It never guesses a parser from a column name.
- `Database.transaction` gives a callback a scoped database whose handles share one
  connection. `Transaction_port` and `Repository_set` are the application-level port over
  it, so services can compose repositories without naming PostgreSQL.

The concrete proof is the account update flow. It moves to `[@@deriving patch]` and both
of its row decoders use `stored_row`; the OpenAPI document, route index, and error index
are unchanged.

## Why

The endpoint DSL already derives the contract from one declaration. Validation and
persistence were the next place where the same fact was written twice.

The account update flow was the useful first target because it is the compatibility test:
it distinguishes omitted, `null`, and empty for `bio`/`image`, and treats `null` as
unchanged for `email`/`username`/`password`. The generator preserves all three wire
states (`Absent`/`Null`/`Value`). One deliberate limit: the generator does not decide
what `Null` or `""` means. The account DTO still maps both to "clear" for profile fields
and `null` to "unchanged" for credentials. That policy lives in `validate_update_fields`,
the same domain mapping as before; the generator only removes the hand-written record,
`[@default]`s, and `Json_field.String.t` fields. The unchanged baseline and the new
compatibility test are what prove none of that behavior moved.

The transaction work fixes a boundary in the wrong layer. Adapters such as
`Postgres_workspace_repository.create_team` opened their own transaction to add the owner
membership, so a use case could not compose two repositories atomically and the adapter
decided the unit of work. `create_team`/`create_project` are now single-statement
inserts, and `Workspace_service` opens one `Transaction_port.run` around the insert and
the membership write, so a rollback leaves neither. Adding another generator was deferred
until these derivations proved themselves on a real feature.

[`docs/product/derived-boundaries.md`](docs/product/derived-boundaries.md) is the
executable account of all four; `make check` compiles and runs its OCaml blocks.

## Contract and architecture

No contract change. `contract matches baseline.json (57 operations)`, the route, schema,
and error indices are byte-identical, and the regenerated TypeScript client and UI build
unchanged.

The module map grows from 105 to 109 modules and 36 to 39 test files. Application services
depend on `Transaction_port` and `Repository_set`; nothing under `lib/application` imports
`Database` or `Caqti`, so `make architecture-rules` still holds. The trace tool learned to
expand `Repository_set.field.method` into the real domain port, so the printed chain still
ends at the adapter and the SQL.

## Verification

- `make verify` (check + docs + check-client) passes.
- `make check` passes contract baseline, route/schema/error indices, endpoint
  conventions, hygiene, architecture rules and map, module map, docs graph, and trace.
- `make trace createTeam` now prints `Transaction_port.run,
  Workspace_port.create_team, Workspace_port.upsert_team_member` and both
  `CreateTeam`/`AddTeamMember` queries.
- New and extended tests:
  - `test/account_test.ml` "update compatibility": omitted vs `null` vs `""`, legacy
    credential nulls, empty patch `422`, unknown field `400`, and no partial write.
  - `test/derived_request_test.ml`: constraint accumulation, code-point lengths, strict
    patch decoding, and patch constraint validation.
  - `support/postgres_support/test/derivation_test.ml`: `stored_row` conversion, and that
    fields after a failure are not evaluated.
  - `test/workspace_transaction_test.ml`: team and project commit with their owner, and
    roll back when the membership write fails; nested scopes are rejected.
  - `test/transaction_scope_test.ml` and `test/integration/transaction_test.ml`:
    lifecycle outcomes, cancellation, and the database scope's commit and rollback.
  - `test/openapi_schema_error_test.ml`: unsupported and invalid constraints are located
    PPX errors.

## Also in this branch

- `Json_schema` counts Unicode code points, not bytes, for `minLength`/`maxLength`; the
  request validator and the contract tests share that implementation.
- `Json_field.present_of_yojson` is the non-nullable patch decoder, and `Json_field.t` is
  now a recognized schema shape.
- `support/lifecycle/transaction_scope.ml` extracts the start/commit/rollback lifecycle so
  the database adapter and its tests share one implementation.
- `docs/product/database-decoding-combinators.md` points at the application port.

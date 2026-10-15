<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# State each operation fewer times, and test on PostgreSQL

This lands #39 on `main`. #39 was based on #37 (`framework-simplify`) and merged into
that branch after #37 had already merged, so its three commits never reached `main`.
This PR also includes the module-map fix that turns `main`'s CI green again (below).

## What changed

Writing a feature cost more than it should because each operation was restated in many
places. `update_team` was written in 11: the port record type in its `.ml` and `.mli`,
the repository, the service record type in its `.ml` and `.mli`, the closure and record
field in the service, the controller, and an in-memory fake. It is now written in 7, and
the copy that could silently disagree with the real one (the fake) is gone. Across the
three commits: 89 files, 1,485 lines added, 3,148 removed.

**`db0b43b`: framework cuts.**
- `Group` is removed. Once #37 moved prefixes to `Route.scope`, it only carried tags and
  a policy, and the app never set a policy. Builders take `~tags` and `~policy`.
- `Api_codec.Request.of_module`, `Response.of_module`, and `Request.identity` are removed.
  The `request_codec`/`response_codec` derivers now expand to `make`, so a codec is
  either derived or built with `make`.
- `Authentication.optional`/`required` (the fields of `scheme`) and `map_effect` (no
  caller) are removed.

**`b94f2ef`: each port and use case stated once.**
- Ports are interface-only modules (`modules_without_implementation`); the `.ml` copies
  of their types are deleted. `Password_hasher.create` and `Token_service.create`, which
  only built the record, are gone.
- A service's `t` is now the record of ports it uses, and each use case is a top-level
  function taking it first: `Workspace_service.get_team service ~actor id`. Each use
  case is written once in the `.ml` and once in the `.mli`.

**`7a8dc2d`: application tests on PostgreSQL.**
- `test/support/fake_ports.ml` (1,278 lines) is deleted. `Harness.create` and
  `Harness.ports` use the real adapters on one database per test process, built from
  the migrations, emptied before each test, and dropped at exit.
- Rollback tests wrap the real transaction port and fail a write inside it, so the
  database's own transaction rolls back.
- The contract scripts use `Harness.contract_endpoints`, built over a pool that never
  connects, so they still need no database.

**`811d890`: the module map lists every test directory.**
- `main` failed `module-map-check` in CI only. `scripts/module_map.ml`'s
  `test_directories` replaced its result with each subdirectory's result instead of
  adding to it, so only the last directory `readdir` visited survived. `readdir` order
  differs between macOS and Linux, so a map generated on macOS was stale on CI. The scan
  now keeps every result, and the regenerated map lists the `support/*/test` and starter
  suites it had been missing.

## Why

The fakes hid a real discrepancy. Over the fake, a duplicate registry entry name answered
`409`; over a database built from `db/schema.sql` it answered `500`, because
`schema.sql` named the unique constraint differently from the migrations that the
adapter's conflict mapping follows. Production (built by the migrations) was correct.
The test database is now built by the migrations, and `schema.sql` names the constraint
the same way.

## Contract and architecture

No contract change: the baseline, route, schema, and error indices all match. The
architecture rules hold; the module map and architecture map are regenerated.

**Workflow change:** `make check`, and CI's `build-and-unit-test` job, now need
PostgreSQL. Locally run `docker compose up -d db` (the existing development database on
port 5439), or set `DATABASE_URL` to a server where the test user may create databases.
CI gets a `postgres:17-alpine` service container. Without a database, a test fails with
a message saying how to start one. `make test-framework` still needs none.

## Verification

- `make check` passes on each commit against the local `docker compose` database, and
  `make docs` passes.
- All five application suites pass on PostgreSQL. The only failure on the way was the
  constraint drift above.
- `make trace` follows the new call shape: `trace --check` holds for 55 operations.
- A new endpoint test pins that `~tags` is documented, replacing coverage the deleted
  `group_test` had.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

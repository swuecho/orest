<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Select u.email in the team and project user queries

## What changed

`ListTeamUsers` and `ListProjectUsers` in `db/queries.sql` now select `u.email`. The
generated `lib/infrastructure/queries.ml` already has the column, so the build and the
API are unchanged.

## Why

Commit `765f421` added `u.email` to both queries in the generated `queries.ml` (the
user-summary decoder parses it) but not to their source in `db/queries.sql`. Running
`make generate-queries` therefore regenerated the queries without the column and broke
the build. The source now matches the committed generated code, so regenerating is a
no-op for these two queries.

Found while prototyping sqlc column overrides for the workspace repository. The
prototype itself was discarded; this is the only change kept from it.

## Contract and architecture

No contract, route index, or architecture change.

## Verification

- `make check` passes.
- `make generate-queries` (sqlc with the `sqlc-ocaml` plugin) leaves `queries.ml`
  unchanged for these two queries, where before this change it dropped `email`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

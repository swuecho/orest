<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# Simplify orest-web: one way per concept

## What changed

Three commits that make `orest-web` smaller without changing the contract. The framework
source (core, runtime, env, and testing libraries; tests and examples excluded) goes from
4,003 to 3,507 lines. Each commit builds and passes `make check` on its own.

**`9ce0ec2`: remove duplicate names, aliases, and unused exports.**

- `Request_decoder.Codec` was a second name for `Scalar_codec`; everything uses
  `Scalar_codec`. `Error_policy.error_schema` and `error_schema_for` are one function,
  `error_schema ?registry ()`.
- `Server` no longer re-exports `Cors` and `Server_settings` (`Server.cors`,
  `default_cors`, `type cors`, `type settings`) and no longer exports `serve`.
  `Server.handler`/`run` lose `?error_responder`; the `~policy` is the only way to
  choose how fallbacks render.
- `Cors.make`, `Server_settings.make`, and the `Cors.default_*` values are gone. Both
  are public records, so a setting is changed with
  `{ Server_settings.default with port }`.
- Unused exports go: `Route.prefix`, `Request_decoder.map` (`let+` is the same),
  `Security_headers.apply`, `Request_id.request_id_header`, and the `Api_contract`
  types re-exported from `Endpoint`.
- `Policy` has one constructor and four plain accessors (no `Internal`, no
  `?request_error_responses`/`?respond_request_error`). `Response.success` is
  abstract, and the compiler uses `Response.Internal.render`/`document` instead of six
  accessors. `Endpoint_types` and the one-constructor `authentication` wrapper are
  gone.

**`0c78bbe`: explicit auth, prefixes as scopes, errors as one body plus one status.**

- `Endpoint.Controller.Make` is removed. It repeated every builder signature to hide
  `~auth` and `~group`, against the README's rule that authentication is explicit on
  each endpoint. The three app controllers now write `Endpoint.get ~auth ~group ...`.
  `endpoint.mli` goes from 246 to 152 lines.
- A shared path prefix is only a `Route.scope`. `Group.make` keeps `~tags` and
  `~policy`. The app's prefixes moved into its scope functions
  (`/api/projects/:project`) or into literal routes.
- The method index on the endpoint specification is removed: which builder is called
  already decides body or no body. The compiler folds into `endpoint.ml`, so
  `Endpoint_compiler` is no longer a module. The `'context` and `'output` checks remain;
  `docs/product/endpoint-gadt-comparison.md` records the change.
- `Policy.make` answers errors with `~error_body` and `~error_status` (mirroring
  `~request_error_status`) instead of a free-form `~respond_error`. The status function
  drives both the response and the documented catalogue. The health probes use the
  pair and document the same responses as before.

**Third commit: one error module.**

- `Policy` folds into `Error_policy`, so an API reads one module for how errors are
  answered and documented. `Error_policy.make` builds the policy; `respond_error`,
  `respond_request_error`, `error_responses`, and `request_error_responses` read it.
- The free-standing responders go: `Error_policy.respond_error ?registry ?status`,
  `respond_request_error`, `error_responder`, and `request_error_responder` were a
  second way to answer an error beside the policy. `guard` takes the policy instead of
  an optional `~respond`, and `Rate_limit.middleware` takes `?policy` instead of
  `?respond`, so a custom error body reaches `429` responses through the same value.
- `registered_errors`, `request_error_catalogue`, and `log_error` are no longer
  exported. What remains public beyond the policy is the framework's mapping (statuses,
  codes, messages, schema, catalogue), which custom bodies and `scripts/error_index.ml`
  build on.

## Why

AGENTS.md asks for one way per concept, and the framework had several: two names for
the scalar codecs, `make` functions beside public records, three ways to share a route
prefix, two ways to bind authentication, and two ways to choose an error responder. Each
second way is surface a reviewer has to read and keep consistent.

Two error-policy inconsistencies are fixed along the way. Neither affects the app,
which uses the default policy:

- `Policy.make ~registry` without `~error_body` documented the registered statuses but
  answered those errors with 500.
- `~request_error_status` without `~request_error_body` changed the documented status
  but not the one sent.

## Contract and architecture

No contract change: `contract/baseline.json`, `routes.md`, `schemas.md`, and
`errors.md` all match (57 operations). The architecture map is unchanged. The module
map changes only in `Group`'s first doc line. This is a breaking change to the
framework's OCaml API (removed and renamed values, listed above); every caller in this
repository is updated.

`scripts/trace.ml` found an endpoint's handler before its first `~` label. It now skips
the leading `~auth ~group` labels, and `scripts/scaffold.ml` emits the new endpoint
form.

## Verification

- `make check` passes on each commit, and `make docs` (odoc, broken links fatal)
  passes. The contract and error index are unchanged by the third commit.
- `make trace` resolves the handler, service, and queries for workspace
  (`getTeam`), registry (`listProjectRegistryEntries`), and API-key (`createApiKey`)
  operations.
- `test_policy_renders_fallbacks` now also asserts the `Allow` header, absorbing the
  deleted `~error_responder` test. `test_policy_drives_errors_and_documentation`
  exercises `~error_status`/`~request_error_status` at runtime and in the catalogue.
- `make verify` (needs Node for the client check) was not run locally.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

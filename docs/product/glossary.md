# Glossary

The vocabulary the code, the contract, and the tests share. Where a term has one owning
module, it is named.

## Domain

- **Team** — the top-level ownership boundary for projects. A user belongs to a team with
  a role; a personal team is each user's default. Owner: `lib/domain/team.ml`.
- **Project** — a collection of registry entries, owned by a team. Owner:
  `lib/domain/project.ml`.
- **Membership** — a user's role on a team or project. Roles and the capabilities they
  grant are the matrix in `lib/domain/access.ml`.
- **Capability** — a named operation a role may perform (`lib/domain/capability.ml`).
  Services check a capability, not a role string.
- **Registry entry** — a named configuration, template, or prompt. Owner:
  `lib/domain/entry.ml`. Its content is versioned.
- **Version** — an immutable content snapshot of an entry, identified by a monotonically
  increasing number. Owner: `lib/domain/entry_version.ml`.
- **Tag** — a mutable, project-scoped label pointing at one version (`config`, `latest`).
  Owner: `lib/domain/project_tag.ml`, `lib/domain/tag_assignment.ml`.
- **Owner / watcher / star** — a user's relationship to an entry: can edit, is notified,
  or has bookmarked it.
- **Comment** — a threaded comment on an entry, optionally tied to a version. Owner:
  `lib/domain/entry_comment.ml`.
- **Activity** — an append-only record of a change to an entry. Owner:
  `lib/domain/activity.ml`.
- **API key** — a machine credential owned by a user, used as a bearer token. Owner:
  `lib/domain/api_key.ml`.

## Framework (`orest_web`)

- **Endpoint** — one operation: a typed route, a handler, request inputs, a success
  response, and documentation metadata. Built with the endpoint DSL; see
  [`orest-web/README.md`](../../orest-web/README.md).
- **Route** — a typed path pattern whose parameter names become the leading handler
  arguments (`Route.(root / "items" /: id)`). `Route.scope` prepends a shared prefix.
- **Group** — a shared prefix and default tags for a set of endpoints, such as the
  registry routes under a project.
- **Handler inputs** — the authentication context, the decoded body, and the decoded
  query/header parameters, delivered to a handler as curried arguments after the route's
  path parameters.
- **Policy** — how a surface documents and renders errors (`Error_policy.t`), including an
  optional application-error `registry`.
- **Codec** — a typed value that pairs JSON conversion with an OpenAPI schema.
  `Api_codec.Request` decodes a body and validates it into a domain value;
  `Api_codec.Response` encodes a domain value. See
  [JSON error policies and codec helpers](error-policies-and-codecs.md).
- **Contract** — the client-visible description of every operation (`Api_contract`). The
  endpoint DSL is the source; OpenAPI, the generated clients, and the indices are derived.
- **Operation** — one contract entry, identified by a stable lowerCamelCase
  `operation_id`.
- **Component** — a named JSON Schema shared by operations, such as a DTO or a branded id.
- **Error code** — a stable, machine-readable string in the default error body, derived
  from the error constructor. See [`contract/errors.md`](../../contract/errors.md).

## Operations

- **Runtime** — the serving half of the framework (`orest_web_runtime`): the middleware
  stack, socket, CORS, rate limiting, telemetry, and shutdown.
- **Liveness / readiness** — the two probes: liveness answers as long as the process is
  up; readiness checks its dependencies.
- **Deadline** — a per-request time budget that fails a slow handler with a timeout
  before the client gives up.
- **Request id** — a correlation id attached to a request and included in error logs.

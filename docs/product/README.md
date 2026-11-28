# Product documentation

Use these guides to work on and operate the registry API.

## Start here

- [Your first API in 15 minutes](first-api-in-15-minutes.md)
- [Reading guide](reading-guide.md)
- [Glossary](glossary.md)
- [Project setup](setup.md)
- [Deploying to a single host](deployment.md)
- [Resetting a password](resetting-a-password.md)
- [Generated architecture map](architecture-map.md) (`make architecture`)
- Generated endpoint index (`contract/routes.md` in `orest-registry`, `make routes`)
- Generated schema index (`contract/schemas.md` in `orest-registry`, `make schemas`)
- Generated error index (`contract/errors.md` in `orest-registry`, `make errors`)
- [Generated module map](module-map.md) (`make module-map`)
- [Small test fixtures](test-fixtures.md)
- Registry demo data (`db/seed/README.md` in `orest-registry`)
- [HTTP test assertions](http-test-assertions.md)
- [Dependency and directory guide](dependency-and-directory-guide.md)
- [Ports and infrastructure adapters](ports-and-adapters.md)

## HTTP API and contracts

- [Consuming the registry API](consuming-the-registry-api.md)
- [Framework README (`orest_web`)](../../orest-web/README.md)
- [Framework scope: ergonomics first](../decisions/0003-framework-scope-ergonomics-first.md)
- [Proposed: a transport-neutral core with interpreters](../decisions/0004-transport-neutral-core-and-interpreters.md)
- [Server-rendered applications: HTML, redirects, forms, and cookies](../decisions/0005-server-rendered-applications.md)
- [Endpoint combinator pattern](endpoint-combinator-pattern.md)
- [Type-indexed endpoint tutorial](type-indexed-endpoint-tutorial.md)
- [Typed authentication contexts](typed-authentication-contexts.md)
- [JSON error policies and codec helpers](error-policies-and-codecs.md)
- [DTO convention](dto-convention.md)
- [Generated TypeScript client](typescript-client.md)
- [Frontend data layer](frontend-data-layer.md)
- [Typed OCaml client](ocaml-client.md)
- [Request deadlines and telemetry](observability-and-deadlines.md)
- [Contract checks and the mock server](contract-checks.md)
- [The executable contract](executable-contract.md)
- [Typed queries with qb](typed-queries.md)
- Registry web UI (`ui/` in `orest-registry`)

## Domain, application, and infrastructure

- [Opaque domain types](opaque-domain-types.md)
- [Structured application error model](structured-error-model.md)
- [Scoped application resource lifecycle](scoped-resource-lifecycle.md)
- [Database query and row-decoding combinators](database-decoding-combinators.md)
- [Design: teams, projects, and collaborative entries](team-and-projects-design.md)

## Design background

- [Endpoint implementation: without and with GADTs](endpoint-gadt-comparison.md)
- [Where a handler's arguments come from](curried-handler-arguments.md)

- [Derived request and persistence boundaries](derived-boundaries.md): shared constraints, generated patches, row mappings, and transaction scopes.

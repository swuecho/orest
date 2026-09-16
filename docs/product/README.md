# Product documentation

Use these guides to work on and operate the registry API.

## Start here

- [Project setup](setup.md)
- [Generated architecture map](architecture-map.md) (`make architecture`)
- [Generated endpoint index](../../contract/routes.md) (`make routes`)
- [Small test fixtures](test-fixtures.md)
- [Registry demo data](../../db/seed/README.md)
- [HTTP test assertions](http-test-assertions.md)
- [Dependency and directory guide](dependency-and-directory-guide.md)
- [Ports and infrastructure adapters](ports-and-adapters.md)

## HTTP API and contracts

- [Consuming the registry API](consuming-the-registry-api.md)
- [Framework README (`orest_web`)](../../orest-web/README.md)
- [Endpoint groups](endpoint-groups.md)
- [Endpoint combinator pattern](endpoint-combinator-pattern.md)
- [Type-indexed endpoint tutorial](type-indexed-endpoint-tutorial.md)
- [Typed authentication contexts](typed-authentication-contexts.md)
- [JSON error policies and codec helpers](error-policies-and-codecs.md)
- [DTO convention](dto-convention.md)
- [Generated TypeScript client](typescript-client.md)
- [Frontend data layer](frontend-data-layer.md)
- [Generated OCaml client](ocaml-client.md)
- [Typed payloads plan](typed-payloads-plan.md)
- [Request deadlines and telemetry](observability-and-deadlines.md)
- [Contract checks and the mock server](contract-checks.md)
- [The executable contract](executable-contract.md)
- [Generating the query modules with sqlc-ocaml](sqlc-generation.md)
- [Registry web UI (`ui/`)](../../ui/README.md)

## Domain, application, and infrastructure

- [Opaque domain types](opaque-domain-types.md)
- [Structured application error model](structured-error-model.md)
- [Scoped application resource lifecycle](scoped-resource-lifecycle.md)
- [Database query and row-decoding combinators](database-decoding-combinators.md)
- [Typed sqlc query cardinality](typed-query-cardinality.md)
- [Registry plan: config, template, and prompt management](registry-plan.md)
- [Design: teams, projects, and collaborative entries](team-and-projects-design.md)
- [Phase 1 plan: tenancy, projects, and authorization](phase-1-tenancy-plan.md)
- [Phase 2 plan: collaborative entries](phase-2-collaboration-plan.md)

## Design background

- [Endpoint implementation: without and with GADTs](endpoint-gadt-comparison.md)
- [Why `request` seems to disappear](ocaml-hidden-request-parameter.md)

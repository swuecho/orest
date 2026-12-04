# Product documentation

Guides for building with and contributing to the `orest` typed HTTP framework.

## Start here

- [Your first API in 15 minutes](first-api-in-15-minutes.md)
- [Reading guide](reading-guide.md)
- [Glossary](glossary.md)
- [Project setup](setup.md)
- [Generated architecture map](architecture-map.md) (`make architecture`)
- [Generated module map](module-map.md) (`make module-map`)
- [Small test fixtures](test-fixtures.md)
- [HTTP test assertions](http-test-assertions.md)
- [Dependency and directory guide](dependency-and-directory-guide.md)
- [Ports and infrastructure adapters](ports-and-adapters.md)

## HTTP API and contracts

- [Framework README (`orest_web`)](../../orest-web/README.md)
- [Framework scope: ergonomics first](../decisions/0003-framework-scope-ergonomics-first.md)
- [Proposed: a transport-neutral core with interpreters](../decisions/0004-transport-neutral-core-and-interpreters.md)
- [Server-rendered applications: HTML, redirects, forms, and cookies](../decisions/0005-server-rendered-applications.md)
- [Endpoint combinator pattern](endpoint-combinator-pattern.md)
- [Type-indexed endpoint tutorial](type-indexed-endpoint-tutorial.md)
- [Request and response codecs, step by step](codec-derivers-tutorial.md)
- [`[@check]`: field rules in ArkType syntax](check-syntax.md)
- [Typed authentication contexts](typed-authentication-contexts.md)
- [JSON error policies and codec helpers](error-policies-and-codecs.md)
- [DTO convention](dto-convention.md)
- [Generated TypeScript client](typescript-client.md)
- [Typed OCaml client](ocaml-client.md)
- [Request deadlines and telemetry](observability-and-deadlines.md)
- [Contract checks and the mock server](contract-checks.md)
- [The executable contract](executable-contract.md)
- [Typed queries with qb](typed-queries.md)

## Domain, application, and infrastructure patterns

- [Opaque domain types](opaque-domain-types.md)
- [Structured application error model](structured-error-model.md)
- [Scoped application resource lifecycle](scoped-resource-lifecycle.md)
- [Database query and row-decoding combinators](database-decoding-combinators.md)

## Design background

- [Endpoint implementation: without and with GADTs](endpoint-gadt-comparison.md)
- [Where a handler's arguments come from](curried-handler-arguments.md)
- [Derived request and persistence boundaries](derived-boundaries.md): shared constraints, generated patches, row mappings, and transaction scopes.

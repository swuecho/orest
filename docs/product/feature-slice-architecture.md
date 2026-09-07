# RealWorld feature-slice architecture

## Overview

The RealWorld API is organized into five feature slices:

```text
users       registration, login, authentication, and account updates
profiles    profile queries, following, and unfollowing
articles    article commands, queries, feeds, and favorites
comments    comment creation, listing, and deletion
tags        tag queries
```

Each slice owns a small controller, DTO module, and application service. Request
validation lives at the DTO boundary. A separate command module is used only
when a use case needs a named input structure that is not already represented
by a domain type. Repository contracts live in `lib/ports`, separate from
both their application consumers and infrastructure implementations. Shared
HTTP, domain, security, and persistence mechanisms remain reusable
infrastructure.

```text
Feature controller
  -> endpoint pipeline
  -> feature DTO
  -> validated command
  -> feature service
  -> narrow outbound port
  -> feature PostgreSQL adapter
```

## Ports and adapters

The outbound repository contracts are owned by `lib/ports`:

```text
lib/ports/realworld_user_port.ml
lib/ports/realworld_profile_port.ml
lib/ports/realworld_article_port.ml
lib/ports/realworld_comment_port.ml
lib/ports/realworld_tag_port.ml
lib/ports/todo_repository.ml
```

Application services depend on these contracts but not on PostgreSQL.
Infrastructure adapters also depend on the contracts in order to implement
them. The executable connects each adapter to the service that requires its
port.

```text
Application service -> repository port <- PostgreSQL adapter
```

Moving the contracts out of `lib/application` makes their boundary role
explicit: they are not use-case implementations and they are not persistence
implementations.

Repository ports return `App_error.t`, which is part of their application-facing
contract. PostgreSQL adapters translate driver failures into
`App_error.Infrastructure_failure` at the infrastructure boundary. Each
failure retains its component, operation, stable kind, and private diagnostic.
Application services can therefore compose repository operations directly
instead of repeating an error adapter at every call site.

## Enforced build boundaries

Each architectural layer, HTTP feature, and application test-support package is
a separate wrapped Dune library with explicit module ownership:

```text
todo_backend_domain
todo_backend_ports
todo_backend_application
todo_backend_infrastructure
orest_web
orest_web_testing
todo_backend_todo_web
todo_backend_realworld_web
todo_backend_config
todo_backend_app
todo_backend_test_support
```

Wrapping keeps the inward layers' modules under their generated namespace
(`Todo_backend_domain`, `Todo_backend_ports`, and so on), preventing unrelated
libraries from contributing ambiguous global module names. The same applies to the HTTP features and composition: use
`Todo_backend_todo_web.Todo_controller`,
`Todo_backend_realworld_web.Realworld_controller`, and `Todo_backend_app.App`.
A consuming target can open those namespaces explicitly in its Dune flags.
`implicit_transitive_deps false` makes undeclared dependencies unavailable even
when another linked library happens to depend on them. Tests follow the same
rule. The application library uses Lwt without the Unix runtime.

Their declared dependencies enforce this graph during compilation:

```text
domain
  ↑
ports
  ↑                 ↑
application     infrastructure
  ↑                 ↑
web          executable composition root
```

More precisely, application and infrastructure both depend on ports and
domain; infrastructure does not depend on application, and web does not depend
on infrastructure. The executable is the only target that links every layer
to construct the running system. An undeclared dependency fails at build time. Changes to declared dependencies
still require review against this graph; Dune cannot infer architectural intent.

## Composition roots

The executable constructs each feature service explicitly from its narrow
repository dependencies:

```ocaml
let users = Realworld_user_service.create ...
let profiles = Realworld_profile_service.create ...
let articles = Realworld_article_service.create ...
let comments = Realworld_comment_service.create ...
let tags = Realworld_tag_service.create ...
```

`Realworld_controller` receives those services as explicit dependencies and
only combines their feature route lists:

```ocaml
User_controller.routes ...
@ Profile_controller.routes ...
@ Article_controller.routes ...
@ Comment_controller.routes ...
@ Tag_controller.routes ...
```

The executable remains the outer composition root. It creates the database
pool, each feature adapter, each service, and the route tree. There is no
aggregate service or repository value through which a consumer can discover
unrelated capabilities.

## Narrow dependencies

Feature services do not receive the complete persistence adapter. They receive
only the capabilities their use cases require:

```ocaml
type Realworld_comment_port.t =
  { create : ...;
    get : ...;
    list : ...;
    delete : ... }
```

The comment service receives comment and article capabilities because comment
authorization and existence checks require article data. It cannot access user,
profile, or tag persistence operations.

Controllers follow the same rule. A comment controller receives the comment
service plus the shared authentication function, rather than the aggregate
RealWorld service.

Feature DTOs follow the same boundary. For example, the comment controller
imports `Realworld_comment_dto`, which validates a request body and produces a
`Comment_body.t` for the service; it has no dependency on user or article
request schemas.

## Enforced module interfaces

Feature services and any non-trivial input modules have explicit `.mli`
interfaces. DTO validation produces opaque domain values directly when
possible. Named input records remain plain data and are constructed only
after request values have been decoded, normalized, and checked.

Service records are also private. Controllers may call the operations exposed
by a service, while only the approved service constructor can assemble those
operations and their dependencies.

## Commands and queries

The slices use a lightweight command/query separation:

- Commands are validated private types and represent requested changes.
- Queries use typed filters and identifiers.
- Services own authorization and orchestration.
- Repositories own persistence and transaction boundaries.

This is not a separate CQRS framework or database model. The distinction is
used only to make application operations and their effects explicit.

## Domain boundaries

Database and HTTP primitives are converted into opaque domain values at the
application boundary:

```text
User_id.t       Article_id.t       Comment_id.t
Email.t         Username.t         Slug.t
Article_title.t Article_description.t Article_body.t Article_tag.t
Comment_body.t  Password.t         New_password.t    Password_hash.t
```

Identifiers from different aggregates cannot be interchanged accidentally.
Email and username normalization happens before their private values are
created, while PostgreSQL adapters explicitly convert trusted stored values.

The domain entities are split into `Realworld_user`, `Realworld_profile`,
`Realworld_article`, and `Realworld_comment`. The remaining `Realworld` module
is only a compatibility namespace of type aliases and contains no domain logic.

Viewer-dependent query state is represented separately in the ports layer by
`Realworld_profile_view`, `Realworld_article_view`, and
`Realworld_comment_view`. Domain entities therefore do not contain fields such
as `following` or `favorited`; PostgreSQL query adapters assemble those read
projections for application services and HTTP DTOs.

The public user entity does not include a password hash. Login persistence
returns a separate `Realworld_user.login_record`, so password-bearing data is
available only to authentication code.

## Cross-feature collaboration

Feature slices may depend on another feature's narrow capability when required
by a use case. They should not call another feature's controller.

For example:

```text
Delete comment
  -> load article to establish route ownership
  -> load comment
  -> verify article and author relationships
  -> delete comment
```

This collaboration happens in `Realworld_comment_service`, using the article
and comment repository capabilities. It does not depend on the complete article
service or its HTTP representation.

Authentication is shared as a function:

```ocaml
string -> (Realworld.user, App_error.t) result Lwt.t
```

Passing the function instead of the user-service record keeps non-user
controllers unaware of registration, login, and account-update operations.

## Infrastructure slices

The PostgreSQL adapter follows the same feature boundaries:

```text
Postgres_realworld_user_repository
Postgres_realworld_profile_repository
Postgres_realworld_article_repository
Postgres_realworld_comment_repository
Postgres_realworld_tag_repository
```

Each adapter constructs exactly one port record. The executable wires those
ports directly into the feature service that requires them. No service
locator, aggregate service record, or aggregate repository is constructed.

Connection-pool use, Caqti error translation, and transaction execution are
centralized in `Postgres_realworld_support`. Article tag writes and their
transaction boundary remain private to the article adapter.

## Adding a feature

Add a new slice in this order:

1. Define its narrow capability in a dedicated
   `lib/ports/realworld_<feature>_port.ml` module.
2. Implement the capability in a feature-specific PostgreSQL adapter.
3. Create a feature service containing its use cases.
4. Create a feature controller using the endpoint combinators.
5. Construct the service and pass it explicitly to `Realworld_controller` in
   the executable composition root.
6. Add validation, service, and repository tests at their respective boundaries.

Avoid adding feature-specific behavior to `Realworld_controller`; it should
remain route composition-only.

## Design constraints

- Controllers translate HTTP concerns but do not implement business rules.
- Validation is pure and does not access the database.
- Services perform authorization and coordinate repositories.
- Repository capabilities expose application-oriented operations, not raw SQL.
- PostgreSQL transactions contain all writes to one aggregate.
- Shared modules should represent genuinely cross-cutting behavior rather than
  becoming a new location for unrelated feature logic.

This organization keeps the dependency direction explicit while allowing each
feature to evolve and be tested independently.

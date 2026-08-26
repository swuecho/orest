# Ports and infrastructure adapters

For the infrastructure helpers that combine generated queries with safe
stored-row decoding, see
[Database query and row-decoding combinators](database-decoding-combinators.md).

This project uses an outbound ports-and-adapters pattern to keep application
services independent from PostgreSQL, Caqti, generated SQL modules, and other
infrastructure details.

## Dependency direction

```text
                         bin/main
                        /        \
                       v          v
             application      infrastructure
                       \        /
                        v      v
                          ports
                            |
                            v
                          domain
```

Both the application and infrastructure depend on ports:

- The application calls a port because it needs an external capability.
- Infrastructure implements that capability using PostgreSQL or another
  external system.
- The application never imports the infrastructure implementation.
- `bin/main.ml` selects an implementation and supplies it to the application.

This is dependency inversion: policy depends on an abstraction rather than on
the mechanism that fulfills it.

## Port contracts

A port is a narrow record of functions owned by `lib/ports`. It describes what
a use case requires, not how the operation is implemented.

For example, `Realworld_article_port.t` includes operations such as:

```ocaml
type t = {
  create :
    author_id:User_id.t ->
    slug:Slug.t ->
    Realworld.new_article ->
    Article_id.t result_lwt;
  get :
    viewer_id:User_id.t option ->
    Slug.t ->
    Realworld.article option result_lwt;
  (* ... *)
}
```

The contract uses domain values and `App_error.t`. It does not expose SQL rows,
Caqti connections, database exceptions, or Dream request values.

Record-based ports are structural and lightweight. There is no base class,
object hierarchy, or registration framework. A value implements a port when it
provides every field with the required type.

## Infrastructure adapters

An infrastructure module constructs a value of the port type:

```ocaml
let create (database : Database.t) : Realworld_article_port.t =
  let create ~author_id ~slug article =
    (* Execute generated SQL and translate its result. *)
    ...
  in
  let get ~viewer_id slug =
    ...
  in
  { create; get; list; feed; update; delete; favorite; unfavorite }
```

The explicit result annotation is important:

```ocaml
: Realworld_article_port.t
```

It asks the compiler to verify that the adapter implements the complete
contract. Adding or changing a port operation therefore produces compilation
errors in adapters that have not been updated.

The PostgreSQL adapter is also responsible for boundary conversion:

```text
domain value → SQL parameter
database row → domain entity
driver error → App_error
```

For example, opaque values are unwrapped only when creating SQL parameters:

```ocaml
title = Article_title.to_string article.title;
slug = Slug.to_string slug;
```

Infrastructure must not perform HTTP response selection or own business policy.

## Application services

An application service receives the port abstraction:

```ocaml
let create ~(randomness : Runtime.Randomness.t)
    (articles : Realworld_article_port.t) =
  let create ~author_id article =
    let suffix =
      Runtime.Randomness.bytes randomness 4 |> Hex.of_string |> Hex.show
    in
    let slug =
      Slug.with_suffix ~title:(Article_title.to_string article.title) ~suffix
    in
    let* _ = articles.create ~author_id ~slug article in
    ...
  in
  { create; get; list; feed; update; delete; favorite; unfavorite }
```

The service can coordinate domain rules and repository operations without
knowing whether `articles` uses PostgreSQL, an in-memory store, or a test fake.

Services should receive the narrowest port that satisfies the use case. Do not
pass a global database or aggregate repository merely for convenience.

## Composition root

`bin/main.ml` is the outer composition root. It is allowed to know both the
concrete infrastructure adapter and the application service:

```ocaml
let article_repository =
  Postgres_realworld_article_repository.create database
in
let randomness =
  Runtime.Randomness.create ~bytes:Mirage_crypto_rng_unix.getrandom
in
let articles =
  Realworld_article_service.create ~randomness article_repository
in
```

This is where implementation selection belongs. Application and web modules
must not construct PostgreSQL adapters themselves.

## Build-time enforcement

Dune enforces the direction between packages. Infrastructure declares a direct
dependency on ports:

```lisp
(library
 (name todo_backend_infrastructure)
 (libraries
  todo_backend_domain
  todo_backend_ports
  ...))
```

The application also depends on `todo_backend_ports`, but neither application
nor ports depends on `todo_backend_infrastructure`. Importing a PostgreSQL
adapter from application code therefore fails during compilation.

## Testing with a fake adapter

A test can construct the same port record from functions without starting a
database:

```ocaml
let articles : Realworld_article_port.t =
  {
    create = (fun ~author_id:_ ~slug:_ article -> ...);
    get = (fun ~viewer_id:_ slug -> ...);
    list = (fun ~viewer_id:_ filters -> ...);
    feed = (fun ~viewer_id:_ ~limit:_ ~offset:_ -> ...);
    update = (fun ~author_id:_ ~slug:_ ~new_slug:_ update -> ...);
    delete = (fun ~author_id:_ ~slug:_ -> ...);
    favorite = (fun ~user_id:_ ~slug:_ -> ...);
    unfavorite = (fun ~user_id:_ ~slug:_ -> ...);
  }
```

Pass this record to the normal service constructor. Tests then exercise the
same application logic while controlling repository responses and failures.

## Adding a new port

1. Identify the external capability required by one or more use cases.
2. Define a narrow record in `lib/ports`; use domain types in its signature.
3. Accept the port in the relevant application service constructor.
4. Implement the record in `lib/infrastructure`.
5. Translate storage values and errors at the adapter boundary.
6. Construct the adapter and inject it into the service in `bin/main.ml`.
7. Test the service with a small fake port and test the adapter separately
   against PostgreSQL when necessary.

Do not add an operation to an unrelated broad repository. Prefer a
feature-specific port whose fields reflect the exact capabilities its consumer
needs.

## Boundary rules

- Ports contain interfaces, not implementations.
- Ports use domain and application-facing types, not framework types.
- Application services depend on ports, never concrete adapters.
- Infrastructure implements ports and owns external-system translation.
- The composition root chooses and connects implementations.
- Web controllers call services; they do not call repositories directly.
- Cross-feature use cases receive explicit narrow capabilities rather than a
  globally accessible service or database handle.
- Security mechanisms such as JWT signing and Argon2 hashing implement ports;
  application services depend on token and password concepts, not crypto
  libraries, encoded formats, or secrets.

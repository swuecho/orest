# Ports and infrastructure adapters

For the infrastructure helpers that combine generated queries with safe
stored-row decoding, see
[Database query and row-decoding combinators](database-decoding-combinators.md).

This is the recommended structure for an application that outgrows a single
module. The [PostgreSQL starter](../../starter/README.md) keeps its endpoints, table,
and queries together in `starter/src/notes.ml` and calls `Orest_qb.Database`
directly; once several use cases share storage or need fakes in tests, an outbound
ports-and-adapters split keeps application services independent from PostgreSQL,
Caqti, qb statements, and other infrastructure details.

The account example below is illustrative: the modules it names (`Account_port`,
`Account_service`, `Postgres_account_repository`) are not part of this repository.
The layout it assumes is one dune library per layer: `domain`, `ports`,
`application`, `infrastructure`, and the web controllers, wired in `bin/main.ml`.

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

A port is a narrow record of functions owned by the ports library. It describes what
a use case requires, not how the operation is implemented. A port is types only, so
each one is a single `.mli` (the library lists them under
`modules_without_implementation`); there is no `.ml` restating the same type.

For example, an `Account_port.t` could include operations such as:

```ocaml
type t = {
  create :
    email:Email.t ->
    username:Username.t ->
    password_hash:Password_hash.t ->
    Account.t App_effect.t;
  by_email : Email.t -> Account.login_record option App_effect.t;
  by_username : Username.t -> Account.t option App_effect.t;
  by_id : User_id.t -> Account.t option App_effect.t;
  update : User_id.t -> Account.update -> Account.t option App_effect.t;
}
```

The contract uses domain values and `App_error.t`. It does not expose SQL rows,
Caqti connections, database exceptions, or HTTP request values.

Record-based ports are structural and lightweight. There is no base class,
object hierarchy, or registration framework. A value implements a port when it
provides every field with the required type.

## Infrastructure adapters

An infrastructure module constructs a value of the port type:

```ocaml
let create (database : Database.t) : Account_port.t =
  let create ~email ~username ~password_hash =
    (* Execute generated SQL and translate its result. *)
    ...
  in
  let by_email email =
    ...
  in
  { create; by_email; by_username; by_id; update }
```

The explicit result annotation is important:

```ocaml
: Account_port.t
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
email = Email.to_string account.email;
username = Username.to_string account.username;
```

Infrastructure must not perform HTTP response selection or own business policy.

## Application services

An application service is a module of plain functions. Its `t` is the record of ports
it reads and writes through, and each use case takes that record first:

```ocaml
type t = {
  tokens : Token_service.t;
  password_hasher : Password_hasher.t;
  accounts : Account_port.t;
}

let register { password_hasher; accounts; _ } (registration : Account_input.registration) =
  let password_hash = password_hasher.hash registration.password in
  let* created =
    accounts.create ~email:registration.email
      ~username:registration.username ~password_hash
  in
  ...
```

A controller calls it by module, `Account_service.register service registration`, so
each use case is written once in the `.ml` and once (as a `val`) in the `.mli`. The
service coordinates domain rules and repository operations without knowing whether
`accounts` uses PostgreSQL or something else.

Services should receive the narrowest port that satisfies the use case. Do not
pass a global database or aggregate repository merely for convenience.

## Composition root

`bin/main.ml` is the outer composition root. It is allowed to know both the
concrete infrastructure adapter and the application service:

```ocaml
let account_repository =
  Postgres_account_repository.create database
in
let account_service : Account_service.t =
  { tokens; password_hasher; accounts = account_repository }
in
```

This is where implementation selection belongs. Application and web modules
must not construct PostgreSQL adapters themselves.

## Build-time enforcement

Dune enforces the direction between packages. Infrastructure declares a direct
dependency on ports:

```lisp
(library
 (name my_infrastructure)
 (libraries
  my_domain
  my_ports
  ...))
```

The application also depends on `my_ports`, but neither application
nor ports depends on `my_infrastructure`. Importing a PostgreSQL
adapter from application code therefore fails during compilation.

## Testing with a fake adapter

A test can construct the same port record from functions without starting a
database:

```ocaml
let accounts : Account_port.t =
  {
    create = (fun ~email:_ ~username:_ ~password_hash:_ -> ...);
    by_email = (fun _ -> ...);
    by_username = (fun _ -> ...);
    by_id = (fun _ -> ...);
    update = (fun _ _ -> ...);
  }
```

Pass this record to the normal service constructor. Tests then exercise the
same application logic while controlling repository responses and failures.

## Adding a new port

1. Identify the external capability required by one or more use cases.
2. Define a narrow record in the ports library; use domain types in its signature.
3. Accept the port in the relevant application service constructor.
4. Implement the record in the infrastructure library.
5. Translate storage values and errors at the adapter boundary.
6. Construct the adapter and inject it into the service in `bin/main.ml`.
7. Test the service over the real adapters on a test database (as
   `starter/test/notes_test.ml` does for the starter), replacing one operation only
   to inject a failure.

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

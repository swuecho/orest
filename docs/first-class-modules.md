# First-class modules and database connections

## Summary

Most OCaml modules are referred to by a fixed name:

```ocaml
String.length "hello"
```

A **first-class module** is a module packaged inside an ordinary value. That
value can be passed to a function, returned from a function, or stored in a
data structure.

This project uses first-class modules for Caqti database connections:

```ocaml
type connection = (module Caqti_lwt.CONNECTION)
```

Read this as:

> `connection` is a value containing some module that implements the
> `Caqti_lwt.CONNECTION` signature.

The concrete PostgreSQL connection implementation remains hidden, while code
using it can rely on all operations promised by the signature.

## What makes a module first-class?

What makes a module first-class is **packaging it as an ordinary OCaml
value**:

```ocaml
(module English : LANGUAGE)
```

Normally, `English` exists only in OCaml's module language. It is not an
ordinary value, so it cannot directly be passed to a normal function, returned
from one, or stored in a list.

Packaging produces a value whose type is:

```ocaml
(module LANGUAGE)
```

That packaged value can be:

- passed to a function;
- returned from a function;
- stored in a variable, record, or list; or
- selected at runtime.

For example:

```ocaml
module type LANGUAGE = sig
  val greeting : string
end

module English = struct
  let greeting = "hello"
end

let language : (module LANGUAGE) =
  (module English : LANGUAGE)
```

The important distinction is:

```ocaml
English
(* A module, not an ordinary value. *)

(module English : LANGUAGE)
(* A first-class module value. *)
```

Packaging does not permanently change `English` or make every use of it
first-class. The original `English` remains an ordinary module. The expression
`(module English : LANGUAGE)` creates a separate value containing that module,
viewed through the `LANGUAGE` signature.

In general, **first-class** means that something can be manipulated like other
ordinary values. For an OCaml module, the `(module ... : ...)` package is what
provides that capability.

## Modules and values occupy different levels

An ordinary module cannot normally be passed where a value is expected:

```ocaml
module English = struct
  let greeting = "hello"
end

let identity value = value

(* This is not valid: identity English *)
```

`English` is a module, not an expression with a regular value type. Packaging
the module crosses that boundary:

```ocaml
module type LANGUAGE = sig
  val greeting : string
end

let english = (module English : LANGUAGE)
```

Now `english` is an ordinary value with this type:

```ocaml
(module LANGUAGE)
```

It can be passed around like a string, record, or function. The module must be
unpacked before its members can be used:

```ocaml
let greet language =
  let module Language = (val language : LANGUAGE) in
  Language.greeting
```

The two important forms are therefore:

```ocaml
(module Implementation : SIGNATURE)  (* package a module as a value *)
(val packaged : SIGNATURE)           (* unpack a value as a module *)
```

The type annotation is important because it tells OCaml which module
signature forms the package's public interface.

## The project-specific type

The database abstraction declares:

```ocaml
type connection = (module Caqti_lwt.CONNECTION)
```

`Caqti_lwt.CONNECTION` is a module signature. It describes database operations
such as executing queries, validating the connection, and running a
transaction.

Caqti can support different database drivers. Their internal connection types
need not be identical. What they share is an implementation of the
`CONNECTION` signature. Packaging a connection module hides which concrete
driver supplied it.

Conceptually, the package contains:

```text
first-class module value
└── unknown concrete connection module
    ├── find
    ├── exec
    ├── validate
    ├── with_transaction
    └── other operations required by CONNECTION
```

The caller knows the interface but not the concrete implementation. This is
similar to an interface value in an object-oriented language, although the
contents are an OCaml module rather than an object.

## How a connection travels through this project

The database pool stores packaged connection modules:

```ocaml
type t =
  ((module Caqti_lwt.CONNECTION), Caqti_error.t) Caqti_lwt_unix.Pool.t
```

The important part is the pool's successful value type:

```ocaml
(module Caqti_lwt.CONNECTION)
```

`Database.with_connection` asks the pool for one connection and passes the
packaged module to a callback:

```ocaml
let with_connection ~operation database execute =
  Runtime.Database.use database execute
  |> Lwt.map (map_result ~operation)
```

Its public type makes that flow explicit:

```ocaml
val with_connection :
  operation:string ->
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  ('a, App_error.t) result Lwt.t
```

Read the arguments in order:

1. Accept a stable operation name for diagnostics and classification.
2. Accept a connection pool, `t`.
3. Accept a callback that can use one packaged `connection`.
4. Check out a connection and run that callback asynchronously.
5. Translate Caqti errors into application errors.

A repository supplies the callback:

```ocaml
Database.execute database Queries.ListTags.query ()
```

The generated descriptor pairs the SQL-declared operation name with its typed
execution function. `Database.execute` checks out `db`, which is not a record or
raw socket but a first-class module value. The generated execution function
accepts that value and usually unpacks it in a parameter pattern:

```ocaml
let execute (module Db : Caqti_lwt.CONNECTION) params =
  Db.find request (encode_params params)
```

This parameter syntax is a shorter form of unpacking with `let module`.

## Explicit unpacking in transactions

The transaction helper needs to call a member of the packaged connection
directly, so it unpacks the value:

```ocaml
let with_transaction ~operation database execute =
  with_connection ~operation database (fun connection ->
      let module Connection =
        (val connection : Caqti_lwt.CONNECTION)
      in
      Connection.with_transaction (fun () -> execute connection))
```

Follow the names carefully:

- `connection` is a lowercase value containing the package.
- `Connection` is a local module name created by unpacking that value.
- `Connection.with_transaction` accesses an operation from the module.
- `operation connection` passes the original packaged value onward so query
  functions can unpack and use the same connection.

The local module exists only inside the expression following `in`. Naming it
`Connection` does not reveal or change its concrete implementation.

Using the same connection matters for a transaction: all queries in the
callback must run through the connection on which the transaction was opened.

## Inline unpacking versus `let module`

These two styles express the same core operation.

Inline parameter unpacking is concise when the whole function needs the
module:

```ocaml
let validate (module Connection : Caqti_lwt.CONNECTION) =
  Connection.validate ()
```

Explicit unpacking is useful when the package must also remain available as a
value:

```ocaml
let use connection =
  let module Connection =
    (val connection : Caqti_lwt.CONNECTION)
  in
  Connection.with_transaction (fun () -> run_queries connection)
```

The transaction helper uses the second style because it needs both forms.

## Why not use a record of functions?

This project uses records of functions for application ports, so it is
reasonable to ask why a database connection is different.

A small interface can often be represented as a record:

```ocaml
type language = { greeting : string }
```

First-class modules become useful when the abstraction already exists as a
module signature, contains associated types, or has a large family of related
operations. Caqti defines its driver interface using modules, so packaging the
connection preserves that abstraction without manually copying it into a
record.

As a rule for this codebase:

- Application ports use records of functions because they are small,
  project-owned interfaces.
- Database connections use first-class modules because Caqti exposes its
  driver abstraction as a module signature.

## Hidden implementation types

There is a deeper type-system reason for the design. A driver module may
contain types specific to its implementation. Packaging it behind
`Caqti_lwt.CONNECTION` hides those types while preserving the operations that
know how to work with them.

The useful mental model is existential:

> There exists some concrete module implementing `CONNECTION`, but callers do
> not need to know which one.

You do not need existential-type syntax to work with this project. Just
remember that values belonging to a hidden implementation generally cannot be
mixed with values from a different package unless the signature exposes a
safe way to do so.

## First-class modules are not functors

These features are related to OCaml's module system but solve different
problems:

- A **module** groups types and values.
- A **module signature** describes a module's public interface.
- A **functor** is a function from modules to modules.
- A **first-class module** packages a module as an ordinary value.

This database code does not apply a functor when checking out a connection. It
receives an already-created module packaged as a value and temporarily unpacks
it.

## How to read the syntax without getting stuck

When you encounter:

```ocaml
(module Caqti_lwt.CONNECTION)
```

mentally substitute:

```text
a database-connection interface value
```

When you encounter:

```ocaml
let module Db = (val db : Caqti_lwt.CONNECTION) in
```

mentally substitute:

```text
open that interface value locally so its operations can be called
```

When you encounter:

```ocaml
let execute (module Db : Caqti_lwt.CONNECTION) ...
```

mentally substitute:

```text
accept a connection interface value and open it as Db
```

That understanding is sufficient for following repository and generated query
code. The more advanced details of hidden associated types only become
important when designing a new first-class-module API yourself.

## Suggested exercises

1. Write the `LANGUAGE` example above with English and Chinese implementations,
   put both packages in a list, and map `greet` over it.
2. Rewrite an inline parameter such as
   `(module Db : Caqti_lwt.CONNECTION)` using an explicit `let module`.
3. Trace one call from `Database.with_connection` into a generated query and
   mark where the connection is a value and where it is an unpacked module.
4. Compare `Database.connection` with `Realworld_article_port.t`, listing why
   one is a first-class module and the other is a record of functions.

## Related files

- [`../lib/infrastructure/database.mli`](../lib/infrastructure/database.mli)
  exposes the packaged connection type and pool helpers.
- [`../lib/infrastructure/database.ml`](../lib/infrastructure/database.ml)
  unpacks connections for transactions and readiness checks.
- [`../lib/infrastructure/queries.ml`](../lib/infrastructure/queries.ml)
  contains generated query functions that consume packaged connections.
- [`lwt.md`](./lwt.md) explains the asynchronous `result Lwt.t` types wrapped
  around database operations.

# Starter: a notes API

The smallest complete application built on `orest-web`, laid out the way a real one
is. Copy this directory to start a new API.

```
src/notes.ml     the feature: DTOs, validation, authentication, four endpoints
bin/main.ml      the composition root: build the endpoints, serve them
test/notes_test.ml  the same handler driven in process, without a socket
```

It shows one of each thing a first API needs: a response and a request DTO with
derived codecs, a validated body (`422` names the field), a typed path parameter,
public and bearer-authenticated endpoints, a `404` from the error model, a `204`,
and a derived OpenAPI document. Notes are kept in memory, so there is no database.

## Run it here

```sh
opam exec -- dune exec ./orest-web/examples/starter/bin/main.exe
curl localhost:8080/notes
curl -X POST localhost:8080/notes -H 'Authorization: Bearer dev-token' \
  -H 'Content-Type: application/json' -d '{"text":"hello"}'
open http://localhost:8080/docs
```

`NOTES_TOKEN` sets the write token (default `dev-token`) and `PORT` the port
(default `8080`). The test runs with `dune test orest-web/examples/starter`, and with
`make check`.

## Copy it into a new project

`orest-web` is not yet published to opam, so pin it from this repository:

```sh
opam pin add orest-web https://github.com/swuecho/orest.git
```

Copy the three directories, add a `dune-project` containing `(lang dune 3.12)`, and
keep the `libraries` lists in the `dune` files as they are. They name every library
the code uses, which also works in a project that disables implicit transitive
dependencies. Rename `starter` and `Notes` to your own feature.

## Where to go next

- The [PostgreSQL starter](../../../starter/README.md) is this API on a database, with
  qb for queries, changesets and migrations.
- The [executable endpoint tutorial](../../../docs/product/type-indexed-endpoint-tutorial.md)
  covers query parameters and the conformance checker.
- [Shared prefixes, tags, and authentication](../../README.md#shared-prefixes-tags-and-authentication)
  shows `Route.scope` for a resource prefix and naming shared tags once.
- The [registry controller](../../../lib/web/registry/registry_controller.ml) is a
  full feature with a database, scoped routes, and pagination.

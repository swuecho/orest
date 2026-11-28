# Small test fixtures

`Harness.create ()` builds the complete HTTP handler over the real PostgreSQL adapters.
It needs no listening socket, but it does need PostgreSQL: start the development
database with `docker compose up -d db`, or set `DATABASE_URL` to a server on which the
test user may create databases.

Each test process gets its own database, built by the migrations in `db/migrations` the
first time a test asks for one and dropped when the process exits. Every
`Harness.create ()` (and every `Harness.ports ()`) empties it first and restarts its
id sequences, so a test sees no rows from another test and its first row has id 1.

The examples assume the test target opens `Orest_test_support`,
`Orest_app`, and the domain/ports namespaces, as `registry_test` does.

## Replace one repository operation

```ocaml
let harness =
  Harness.create
    ~configure_ports:(fun (ports : App.ports) ->
      {
        ports with
        accounts = { ports.accounts with by_id = (fun _ -> App_effect.return None) };
      })
    ()
in
let reply = Harness.send harness ~token:"any-token" "/api/user" in
assert_equal 401 reply.status
```

`configure_ports` receives the PostgreSQL ports. A record update replaces one
operation and keeps the others, which still read and write the database. Wrap an
existing function to record calls or inject a failure on a particular call, rather
than reimplementing its behavior. `harness.ports` contains the final ports, so it can
also be used for seeding or assertions.

## Fail a write inside a transaction

`Transaction_port.run` hands the unit of work repositories bound to the transaction's
connection, so an operation replaced on the outer ports is not the one the unit of work
calls. Wrap the transaction port instead and replace the operation on the scoped
repositories, as `test/workspace_transaction_test.ml` does; the database then rolls the
real transaction back.

## Service tests

For a service test, take `Harness.ports ()` and build the service's dependency record
from the ports it needs. Use `~readiness` for health probe failures and `~env` for
configuration changes. Keep business behavior in the real service.

## Run only what you are changing

```sh
make test TEST=registry_test          # One application suite
make test TEST=endpoint_test          # One framework suite
make test-watch TEST=registry_test    # Rerun the selected suite on edits
make test-watch                       # Watch all tests
```

Use the OCaml test filename without `.ml`. Unknown or ambiguous names fail
with a list of available suites. Focused runs use `dune exec`, so they execute
even if the previous result was cached. The watcher remains active after a
failure and reruns when source dependencies change; Ctrl-C stops it.

The watcher defaults to `_build_test_watch`, separate from editor and API
watchers. Use `BUILD_DIR=_build_my_tests` to override it for a command, or set
`TEST_WATCH_BUILD_DIR` to change the watcher default.

Run `make test` for all tests or `make test-framework` for the reusable HTTP
framework alone, which needs no database. These commands retain Dune's test caching.
The startup-script regression checks also run under `make check` and the
all-test watcher; they use stub commands and need no Docker daemon.

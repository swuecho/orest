# Small test fixtures

`Harness.create ()` builds the complete HTTP handler over a fresh in-memory
store. It needs no listening socket or PostgreSQL server. Start with that
fixture and change only the capability relevant to the test.

The examples assume the test target opens `Orest_test_support`,
`Orest_app`, and the domain/ports namespaces, as `registry_test` does.

## Replace one repository operation

```ocaml
let harness =
  Harness.create
    ~configure_ports:
      (Fake_ports.with_accounts (fun accounts ->
           { accounts with by_id = (fun _ -> App_effect.return None) }))
    ()
in
let reply = Harness.send harness ~token:"any-token" "/api/user" in
assert_equal 401 reply.status
```

`with_accounts`, `with_entries`, and `with_workspace` receive the existing port
record. Record updates preserve all other operations. Wrap an existing function
to record calls or inject a failure on a particular call, rather than
reimplementing its storage behavior.

## Combine changes

```ocaml
let configure_ports ports =
  ports
  |> Fake_ports.with_accounts (fun accounts ->
         { accounts with by_username = (fun _ -> App_effect.return None) })
in
let harness = Harness.create ~configure_ports () in
Harness.send harness "/api/users"
    ~method_:`POST
    ~json:
      {|{"user":{"username":"alice","email":"alice@example.com","password":"password123"}}|}
```

The helpers retain the shared store used by the other ports, including
cross-feature projections. Each `Harness.create ()` gets a separate store.
If you explicitly supply `~ports`, the callback transforms those ports once
before services and routes are constructed. `harness.ports` contains the final
ports, so it can also be used for seeding or assertions.

For a service test, use `Fake_ports.create ()` and the same helpers, then pass
only the relevant port to the service constructor. Use `~readiness` for health
probe failures and `~env` for configuration changes. Keep business behavior in
the real service; substitute its outbound capabilities.

## Run only what you are changing

```sh
make test TEST=registry_test          # One application suite
make test TEST=endpoint_test          # One framework suite
make test-watch TEST=registry_test    # Rerun the selected suite on edits
make test-watch                       # Watch all database-free tests
```

Use the OCaml test filename without `.ml`. Unknown or ambiguous names fail
with a list of available suites. Focused runs use `dune exec`, so they execute
even if the previous result was cached. The watcher remains active after a
failure and reruns when source dependencies change; Ctrl-C stops it.

The watcher defaults to `_build_test_watch`, separate from editor and API
watchers. Use `BUILD_DIR=_build_my_tests` to override it for a command, or set
`TEST_WATCH_BUILD_DIR` to change the watcher default.

Run `make test` for all database-free tests or `make test-framework` for the
reusable HTTP framework alone. These commands retain Dune's test caching.
The startup-script regression checks also run under `make check` and the
all-test watcher; they use stub commands and need no Docker daemon.

# Small test fixtures

`Harness.create ()` builds the complete HTTP handler over a fresh in-memory
store. It needs no listening socket or PostgreSQL server. Start with that
fixture and change only the capability relevant to the test.

The examples assume the test target opens `Todo_backend_test_support`,
`Todo_backend_app`, and the domain/ports namespaces, as `router_test` does.

## Replace one repository operation

```ocaml
let harness =
  Harness.create
    ~configure_ports:
      (Fake_ports.with_todos (fun todos ->
           { todos with find = (fun _ -> App_effect.return None) }))
    ()
in
let reply = Harness.send harness "/todos/42" in
assert_equal 404 reply.status
```

`with_todos`, `with_users`, `with_profiles`, `with_articles`, `with_comments`,
and `with_tags` receive the existing port record. Record updates preserve all
other operations. Wrap an existing function to record calls or inject a failure
on a particular call, rather than reimplementing its storage behavior.

## Combine changes

```ocaml
let configure_ports ports =
  ports
  |> Fake_ports.with_todos (fun todos ->
         { todos with find = (fun _ -> App_effect.return None) })
  |> Fake_ports.with_tags (fun _ ->
         { list = (fun () -> App_effect.return [ "ocaml" ]) })
in
let harness = Harness.create ~configure_ports () in
Harness.send harness "/api/tags"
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

Run `make test` for all database-free tests or `make test-framework` for the
reusable HTTP framework alone. The startup-script regression checks also run
under `make check`; they use stub commands and need no Docker daemon.

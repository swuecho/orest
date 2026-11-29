# Contract checks and the mock server

The contract is the single description of the API. Two tools make it useful
beyond the server and the generated client: a breaking-change check for CI, and
a mock server for consumers.

## Breaking-change check

`Api_contract_diff.diff ~old ~current` classifies every client-visible
difference as `Breaking` or `Compatible`. Only what a client observes is
compared; tags, summaries, descriptions, response descriptions, and the schema
annotations that only shape the generated client (`x-brand`,
`x-component-name`) are ignored. A `Breaking` change is one where an existing
client can stop working:

- an operation is removed, or its method or path changes;
- a parameter is added and required, or an existing parameter becomes required,
  or its schema changes;
- a required request body is added, or the body becomes required, or its schema
  changes;
- a success response status is removed, or its schema changes;
- authentication becomes required, or the security scheme changes.

Removing a parameter or an error response, adding an optional parameter, and
adding an operation are `Compatible`.

An application commits a baseline of its client-visible contract, by default at
`contract/baseline.json`. It stores a digest for each schema rather than the
schema itself, so it stays small and does not churn when only wording changes.
The digest strips `x-brand` and `x-component-name`, so adding a brand to an
existing field refreshes the generated client types without failing the check or
rewriting the baseline.

Its contract tool (one call to `Orest_web_tools.Cli.run`; see
`orest-web/tools/cli.mli`) runs the check:

```sh
dune exec ./bin/api_tool.exe -- contract            # fail if the contract breaks the baseline
dune exec ./bin/api_tool.exe -- contract --update   # rewrite it after an intended change
```

`check` and `update` run the baseline together with the route, schema, and error
indices and the conventions, so one command covers every committed contract file.

Run `check` in CI, so a contract change that would break a client fails the build.
Reviewing an intended breaking change means running `update` and committing the new
baseline in the same pull request, which makes the breaking change explicit in
review.

The tool reads the contract from the `~contracts` function it was given, typically
`Spec.contracts` over the application's specs or `Endpoint.contracts` over its
endpoints, with no service wired. It needs no database or server.

The compatibility check compares contracts to each other. To check the values an
API actually sends against its own published schema, see
[the executable contract](executable-contract.md).

## Mock server

`Orest_web_runtime.Contract_mock.handler` turns a contract into an `Http.handler` that
answers each documented operation with an example of its first success
response, generated from the response schema:

```ocaml
let handler =
  Orest_web_runtime.Contract_mock.handler
    (Orest_web.Endpoint.contracts endpoints)
```

Unmatched paths answer a JSON `404`. The example generator handles objects
(required properties first), arrays, strings with `format`/`enum`, integers,
numbers, booleans, and `oneOf`/`anyOf` (the first non-null branch).

It is deliberately shallow: it reflects the documented shape, not application
state. Use it to run a consumer — the UI, or another service's tests — against
the contract without the real ports, or as the starting point for a fake that
adds behavior.

### Run it as a dev server

The contract tool's `mock` command serves that handler (default `127.0.0.1:8080`;
`--port` and `--interface` change it), so a frontend pointed at the API base URL
works against the contract with no database. Stop the real server first if it uses
the same port. It reads the contract the same way as the other commands, so it needs
no `DATABASE_URL`:

```sh
dune exec ./bin/api_tool.exe -- mock
curl http://127.0.0.1:8080/notes   # an example built from the response schema
```

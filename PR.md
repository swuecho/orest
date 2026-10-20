<!-- Pull request description. Follows .github/pull_request_template.md. The
     update-pr-body job copies this file into the pull request body on every push. -->

# A transport-neutral core with server, OpenAPI, and client interpreters

This implements [ADR 0004](docs/decisions/0004-transport-neutral-core-and-interpreters.md).
It is stacked on #41: the base is `simplify-app-layers`, so the diff shows only this
work. Retarget to `main` after #41 merges.

## What changed

`orest_web` describes an endpoint once and now interprets that description three
ways: as a server (Dream), as a contract (OpenAPI and the generated indices), and as
a typed OCaml client. One commit per phase; each phase's result, including where it
departs from the plan, is recorded in the ADR.

- **Phase 1 (`3bd452d`): the core no longer depends on Dream.** Routes, decoders,
  bodies, authentication, responses, error policies, and endpoints run over `Http`
  values. `Dream_adapter` in `orest-web.runtime` is the only place Dream meets the
  core, and `make architecture-rules` fails if `orest_web` lists `dream`.
- **Phase 2 (`57f4b36`): `Scalar_codec` prints as well as parses.** `print` is a right
  inverse of `parse`; `map` and `refine` take the inverse conversion.
- **Phase 3a (`c0d891b`): query inputs are part of the route** (`Route.(… /? params)`),
  and `Route.format` renders a target from typed arguments. `?request`, `no_input`,
  and the lazy parameter argument are gone.
- **Phase 3b (`0217b76`): JSON codecs work in both directions.** Request codecs
  encode; response codecs are `('domain, 'wire) t` and decode, and `contramap` still
  needs no inverse. The derivers and every DTO derive both directions.
- **Phase 4a (`162c4a6`): an endpoint is a `Spec` plus `Endpoint.implement`.** The
  per-method `Endpoint` builders are gone. A spec documents its security with
  `Authentication.Security`, and `implement` rejects a policy that documents
  something else. `get` and `delete` handlers take `()` for their body.
- **Phase 4b (`2c03780`): the application's specs live in `lib/api`.** That is the
  DTOs plus 55 `unit ->` specs, with no server dependency. Controllers only attach
  handlers. `App.contracts` builds the contract from specs alone, and every
  contract tool reads it.
- **Phase 5 (`16a03df`): a typed OCaml client.** `Client.call client spec` takes the
  handler's arguments minus the context and decodes the answer with the spec's
  codec. The generated OCaml client and `Api_client`'s string-keyed calls are
  deleted; `Api_client` keeps only the transport types. The TypeScript client is
  unchanged.
- `51be69c` fixes odoc references the phases made ambiguous.

## Why

The endpoint description was compiled into a Dream handler as soon as it was
declared, so only Dream could consume it. The OCaml client therefore called the API
by operation id with string-keyed arguments, from generated code, and every codec
worked in one direction only. Keeping the typed description as a value lets a
server, the tools, and a client share it. A changed spec is now a compile error at
every call site, on both sides of the wire.

## Contract and architecture

- **Wire API:** unchanged. `make check` reports the same 57 operations, schema index,
  error index, and route index after every phase.
- **Framework API: breaking, by design.**
  - Endpoints are built only with `Endpoint.implement ~auth spec handler`.
  - Handler arguments are path parameters, query inputs, context, then body (`()`
    for `get` and `delete`).
  - `Scalar_codec.map`/`refine`, `Api_codec.*.make`, and `Response.success` changed
    shape.
  - `Request_id`, `Endpoint_operation`, and the body-limit middleware moved to the
    runtime.

  All four controllers, the health probes, every framework test, example, and
  compiled document were migrated.
- **Architecture:**
  - new libraries `orest_api` (`lib/api`) and `orest_web_client` (`orest-web/client`);
  - `support/client_generator` removed;
  - layer rules now forbid `dream` in `orest_web`, `orest_api`, `orest_web_client`,
    and `api_client`.

  `docs/product/architecture-map.md` and `module-map.md` are regenerated.

## Verification

- `make verify` passes locally, against PostgreSQL. I ran the client stage with
  `CLIENT_BUILD_DIR` set because a local `dune --watch` held `_build`.
- New tests, each of which fails when its behaviour is removed:
  - `orest-web/test/core` runs the pipeline with no server linked, and checks the
    security mismatch, `reformat`, the query round trip (a swapped getter of the same
    type), and that `format` and `apply` agree.
  - `property_test` checks the codec law for every built-in codec.
  - `test/wire_codec_test.ml` checks it for every hand-written domain codec.
  - `test/derived_request_test.ml` checks every derived codec shape in both
    directions.
  - `test/api_routes_test.ml` reformats all 57 specs from canonical samples. A tag
    printer broken on purpose failed it.
  - `openapi_contract_test` pins that the specs' contract equals the served
    endpoints'.
  - `orest-web/test/client_test.ml` covers the client.
  - `test/api_key_test.ml` now uses typed calls, checked against the contract.
- Mutation testing (`make mutation`) needs the 5.3 devcontainer and was not run.
  Hand-made mutants stood in for it on `Scalar_codec` and the route test.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

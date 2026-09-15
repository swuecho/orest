# The executable contract

The endpoint contract is already one source for the route, the decoder, the
documented schema, the OpenAPI document, and the generated client. This note
covers the last step: checking that the values an API actually sends and receives
match the schema it publishes, so the contract is not only descriptive but
*executable*.

## Why

A codec and a schema are derived from the same OCaml type, but they can still
drift from the wire. A manual `to_yojson`, a `Response.contramap` that forgets a
field, a `Response.wrap` envelope, or a `[@key]` added to only one side produces
a response that typechecks and passes its handler tests while violating the
published contract. A generated client then fails at runtime on a field the
document promised.

The framework's own invariant is that route, parameters, and errors cannot
disagree with their documentation. Schema conformance extends the same idea to
the payloads.

## The validator

`Json_schema` (in `support/json_schema`) validates a JSON value against the
subset of JSON Schema that `openapi_schema` and `Openapi_schema_runtime` emit:

- `type` (including a list of types), `properties`, `required`,
  `additionalProperties: false`
- `items`, `prefixItems`, `minItems`/`maxItems`
- `enum`, `const`
- `minLength`/`maxLength`, `minimum`/`maximum`
- `anyOf` (including the `anyOf` form of an `option`), `oneOf` (payload variants)

It returns every violation with a JSONPath-like location:

```ocaml
match Json_schema.validate ~schema value with
| Ok () -> ()
| Error errors ->
    List.iter (Format.printf "%a\n" Json_schema.pp_error) errors
(* $.user.email: is required *)
(* $.tags[1]: expected string, got integer *)
```

Documentation-only keywords (`format`, `description`, `x-component-name`,
`x-brand`) are ignored; unknown keywords are ignored rather than rejected, so a
schema may carry annotations the validator does not know.

## Contract conformance in tests

`Orest_web_testing.Conformance` applies the validator to an
`Api_contract.operation` list:

```ocaml
val find_operation :
  Api_contract.operation list -> method_:Dream.method_ -> target:string ->
  Api_contract.operation option

val check_request : ... -> failure list
val check_response : ... -> failure list

val send :
  Dream.handler -> Api_contract.operation list -> ... -> Http_harness.reply
```

`send` is `Http_harness.send` plus a response check: it matches the request to
an operation, validates the response body against the schema documented for the
returned status, and raises `Failure` with the operation id, the direction, and
every violation.

The application's `Harness.send` (`test/support/harness.ml`) wraps
`Conformance.send` and carries the contract built from `App.endpoints`, so every
integration test that goes through the harness validates its responses. A drift
fails the next test run instead of the next generated client:

```
contract conformance:
getProjectRegistryEntry response: $.entry.owners[0]: expected string, got integer
```

Pass `~validate:false` only to inspect a deliberately non-conformant response.

`check_request` validates a request body against the documented one, for a test
that wants to assert its own input matches the contract (a negative test
intentionally sends a non-conformant body and should not use it).

## Contract-driven checks

Two checks cover the whole surface without hand-written cases:

- **Every mock example.** `Contract_mock.example` generates the example the mock
  server answers with. `test/openapi_contract_test.ml` validates that example
  against the schema it was generated from, for every operation, so a broken
  generator (the thing `make mock` and consumer tests rely on) fails CI.
- **Every integration response.** Because `Harness.send` validates, the existing
  `account_test`, `api_key_test`, and `registry_test` suites already check the
  real handler responses against the contract.

Adding an endpoint and using the harness therefore gives it contract conformance
with no extra code.

## Limitations

- The validator implements the framework's schema subset, not all of JSON Schema.
  `pattern` and `format` are not enforced (they document rather than constrain
  the framework's values). If a DTO relies on `pattern` for correctness, validate
  that in the codec's `validate` function, which is where the framework already
  runs domain validation.
- Only inline schemas are validated. The contract's schemas carry their component
  name as an `x-component-name` annotation and are componentized later by
  `Openapi_document`, so no `$ref` resolution is needed. A document that has
  already been componentized is not a valid input.

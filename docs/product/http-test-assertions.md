# HTTP test assertions

`Orest_web_testing.Http_assert` checks the plain replies returned by
`Http_harness.send` or the application's `Harness.send`. It adds no production
or test-runner dependency. A failed check raises `Failure` with the response
body and a description of the mismatch.

```ocaml
module Http_assert = Orest_web_testing.Http_assert

let test_health _ =
  let app = Harness.create () in
  let reply = Harness.send app "/health/live" in
  Http_assert.status 200 reply;
  Http_assert.json (`Assoc [ ("status", `String "up") ]) reply;
  Http_assert.header ~name:"access-control-allow-origin" "*" reply
```

The application's [registry tests](../../test/registry_test.ml) use these helpers
for health responses, CORS headers, and invalid registry inputs.

## Status and JSON

`status expected reply` checks only the status. A mismatch includes both values:

```text
HTTP status: expected 201, actual 500
Response body:
{"error":"internal server error","code":"internal_error"}
```

`json expected reply` compares the complete parsed JSON value. Object field
order is ignored, array order is preserved, and numeric representation is exact
(`1` differs from `1.0`). Missing and unexpected fields fail the comparison.
It reports the first difference, for example:

```text
JSON at $/items/0/name: expected "Notebook", actual "Pen"
Response body:
{"items":[{"name":"Pen"}]}
```

Paths use JSON Pointer escaping (`~1` for `/`, `~0` for `~`), with `$` marking
the root. Invalid JSON produces a diagnostic with the parsing error and raw
body. For responses containing generated ids or tokens, keep using extraction
helpers to inspect selected fields; `json` is an exact comparison, not a subset
matcher.

## Headers

```ocaml
Http_assert.header ~name:"content-type" "application/json" reply;
Http_assert.no_header ~name:"x-internal-debug" reply
```

Names are case-insensitive; values are exact and case-sensitive. If a header
appears several times, `header` succeeds when any occurrence matches. It does
not join values or parse comma-separated lists. Missing or mismatched values
produce a diagnostic listing the actual values. `no_header` checks absence.

## Validation errors by field

For the framework's default `details` array:

```ocaml
Http_assert.status 422 reply;
Http_assert.validation ~field:"title" "can't be blank" reply
```

This looks for the message in a response such as:

```json
{"error":"title can't be blank","code":"invalid_input","details":[{"field":"title","message":"can't be blank"}]}
```

For a field-to-messages error object:

```ocaml
Http_assert.validation ~format:Http_assert.Field_map ~field:"email"
  "is invalid" reply
```

This checks `{"errors":{"email":["is invalid"]}}`. Additional fields and
messages are allowed. The assertion checks message membership, not the entire
error schema or HTTP status; assert status separately. Custom error formats can
use `json` for exact comparisons.

## Run the checks

```sh
make test TEST=http_assert_test
make test TEST=registry_test
```

The [assertion regression suite](../../lib/web/framework/test/http_assert_test.ml)
checks success cases and failure messages, including nested JSON differences,
missing fields, invalid JSON, repeated headers, and both validation formats.

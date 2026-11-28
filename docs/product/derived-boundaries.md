# Derived request and persistence boundaries

The endpoint contract and generated SQL meet at three explicit boundaries:
request validation, patch decoding, and stored-row conversion. Derivation removes
repeated mechanics while services retain authorization, business rules, and
transaction boundaries.

The OCaml blocks on this page form one executable example. `make docs-examples`
and `make check` compile and run them directly from this Markdown.

## Shared field constraints

`request_codec` checks supported `openapi.*` field constraints before any domain
conversion added with `Api_codec.Request.and_then`. The same attributes describe OpenAPI and
therefore the generated client schemas. Errors accumulate across constrained
fields and are rendered as the normal `422` validation response.

```ocaml
open Orest_web
open Orest_web_testing

type settings = {
  title : string; [@openapi.minLength "1"] [@openapi.maxLength "20"]
  bio : string option; [@openapi.maxLength "100"]
  limit : int; [@openapi.min "1"] [@openapi.max "50"]
}
[@@deriving yojson, openapi_schema, response_codec, patch]
```

Supported constraints are string length (`minLength`, `maxLength`), string `enum`,
numeric `min`/`max`, and list/array `minItems`/`maxItems`. Option and generated patch
fields validate only supplied values. String lengths count Unicode code points.
Invalid bounds and constraints on incompatible field types are PPX errors.

Constraints do not normalize input: trimming and domain conversion remain
explicit. They apply to annotated fields of the record deriving `request_codec`;
this does not recursively generate validators for nested named DTOs. Formats are
schema annotations. A `pattern` on a derived request is rejected until a compatible
runtime implementation exists; use an explicit domain parser for that validation.

## Parse fields into domain types

A field the handler receives as a domain type is marked with how it is read:
`[@parse f]` takes a domain parser, `f : string -> ('a, string) result`, and
`[@validate f]` takes a field rule that names its own errors,
`f : field:string -> string -> 'a Validation.t`, such as one built with
`Validation.string`. Under an `option`, either one applies to a supplied value. Under
a `list`, `[@parse]` applies to each element, and its errors are named `field[i]`.

The record is then the value the handler receives. `request_codec` generates its wire
form, `<name>_wire`: the same record, with `[@key]`, `[@default]`, and the `openapi.*`
attributes, and each parsed or validated field a `string` on the wire. The contract
documents that wire record and a client sends it. A body whose JSON does not match the
wire record is a `400`. Field constraints are checked next. Then every field is
converted, and a field that does not parse is a `422` naming it. Independent field
errors accumulate. `<name>_codec` is then ready to use as a body. A rule that spans
fields, or a conversion to an application type, is added with
`Api_codec.Request.and_then`, which receives the converted record.

```ocaml
type role = Admin | Member

let parse_role = function
  | "admin" -> Ok Admin
  | "member" -> Ok Member
  | _ -> Error "must be admin or member"

let validate_name ~field value =
  Validation.string ~field [ (Validation.nonempty, "can't be blank") ] value

type invite = {
  role : role; [@parse parse_role]
  name : string; [@validate validate_name]
  note : string option; [@validate validate_name] [@default None]
}
[@@deriving request_codec] [@@openapi.component "Invite"]

let invite_endpoint =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ~operation_id:"createInvite"
       ~body:invite_codec
       ~response:(Response.json Api_codec.Response.string)
       ~security:Authentication.Security.public
       Route.(root / "invites"))
    (fun () invite ->
      let role = match invite.role with Admin -> "admin" | Member -> "member" in
      App_effect.return (String.concat " " ([ role; invite.name ] @ Option.to_list invite.note)))

let () =
  let handler =
    Orest_web_runtime.Router.router (Orest_web_runtime.Router.routes [ invite_endpoint ])
  in
  let send json = Http_harness.send handler ~method_:`POST ~json "/invites" in
  Http_assert.json (`String "admin Ada") (send {|{"role":"admin","name":" Ada "}|});
  let invalid = send {|{"role":"owner","name":"","note":""}|} in
  Http_assert.status 422 invalid;
  Http_assert.validation ~field:"role" "must be admin or member" invalid;
  Http_assert.validation ~field:"name" "can't be blank" invalid;
  Http_assert.validation ~field:"note" "can't be blank" invalid;
  Http_assert.status 400 (send {|{"role":"admin","name":1}|})
```

A parsed field is a string on the wire. A field whose wire form is anything else is
decoded by its JSON type and checked with `Api_codec.Request.and_then`. A record with no parsed or
validated field is its own wire form, and derives its JSON conversion and schema
itself, as in the section above.

## Generate a patch DTO

`patch` derives `settings_patch`, its strict JSON decoder, OpenAPI schema, and
`settings_patch_codec`. The source record must contain only editable fields. Do
not derive patches from a response record containing server-owned fields such as
an ID, owner, or creation timestamp.

Enable `ppx_deriving_yojson` and `ppx_openapi_schema` in the Dune preprocessing
stanza and link `dto_support` (`orest-web.dto_support` for installed consumers).

- A non-nullable field becomes an option: absent means unchanged; a value means
  replace; explicit null is rejected.
- A nullable field becomes `Json_field.t`: `Absent` means unchanged, `Null` means
  clear, and `Value value` means replace.
- Field constraints and wire names are preserved. All patch fields are optional.
- If the source names an OpenAPI component, the generated component adds `Patch`.

The handler still decides whether a patch is authorized and applies it to its
resource. In this example it applies to a fixed value, with no persistence.

```ocaml
let current : settings = { title = "Original"; bio = Some "About me"; limit = 10 }

let apply (patch : settings_patch) : settings =
  let bio =
    match Json_field.to_option patch.bio with
    | None -> current.bio
    | Some replacement -> replacement
  in
  {
    title = Option.value patch.title ~default:current.title;
    bio;
    limit = Option.value patch.limit ~default:current.limit;
  }

let endpoint =
  Endpoint.implement ~auth:Authentication.public
    (Spec.patch ~operation_id:"patchExampleSettings"
       ~summary:"Update the supplied settings fields"
       ~body:settings_patch_codec
       ~response:(Response.json settings_response)
       ~security:Authentication.Security.public
       Route.(root / "settings"))
    (fun () patch -> App_effect.return (apply patch))

let handler =
  Orest_web_runtime.Router.router (Orest_web_runtime.Router.routes [ endpoint ])

let () =
  let send json = Http_harness.send handler ~method_:`PATCH ~json "/settings" in
  let unchanged = send "{}" in
  Http_assert.status 200 unchanged;
  Http_assert.json (settings_to_yojson current) unchanged;
  let cleared = send {|{"bio":null,"title":"New"}|} in
  Http_assert.status 200 cleared;
  Http_assert.json
    (settings_to_yojson { current with title = "New"; bio = None })
    cleared;
  Http_assert.status 400 (send {|{"title":null}|});
  Http_assert.status 400 (send {|{"unknown":true}|});
  Http_assert.status 422 (send {|{"limit":51}|});
  Http_assert.status 422 (send {|{"title":""}|})
```

An empty patch is structurally valid. Use `Api_codec.Request.and_then` to reject empty
updates if that is the application's policy. Domain conversion runs after structural
constraints succeed. Generated patch types currently support monomorphic records.

## Derive a row decoder from an explicit mapping

The `stored_row` expression extension takes an operation expression followed by a
record mapping. Field expressions marked `stored.parse`, `stored.optional`, or
`stored.list` are parsed through `Stored_value`; unmarked fields are total mappings.
The result is a fail-fast `('domain, App_error.t) result`. The extension is the
`ppx_stored_row` rewriter in `support/postgres_support/ppx`, beside the `Stored_value`
module its expansion calls, so a persistence library preprocesses with
`(pps ppx_stored_row)` and needs nothing from the OpenAPI ppx.

Read the actual [account decoder](../../lib/infrastructure/postgres_account_repository.ml)
for a production use. Its mapping converts the ID directly, parses email and
username, and preserves nullable profile fields. The extension does not infer
parsers, rename columns, or impose a domain model on generated SQL.

A parser failure names the operation and target field and stays an infrastructure
failure; invalid persisted values must not become client validation errors. The
[derivation test](../../support/postgres_support/test/derivation_test.ml) checks
nullable/list conversion and that fields after a failure are not evaluated.

Use the existing `Database.execute_one`, `execute_first`, or `execute_list` with
the generated decoder. See [Database decoding combinators](database-decoding-combinators.md).

## Share a transaction across repositories

Two layers cooperate. `Database.transaction ~operation database callback` is the
adapter-level primitive: it gives the callback a scoped `Database.t`, and every
repository built from that handle shares one connection. It keeps the rollback,
cancellation, and nesting guarantees below. Services never call it directly.

`Transaction_port.run ~operation repositories callback` is the application-level
port. It takes the ports the service holds, opens one `Database.transaction`, and
passes scoped replacements to the callback. The service names only domain ports.

`Postgres_transaction.create database` implements the port; a test double snapshots
its store and restores it when the callback fails. The production use is in
[`Workspace_service`](../../lib/application/workspace_service.ml): `create_team`
inserts the team and then adds the acting user as owner with `upsert_team_member`, and
`create_project` composes the same two writes, each pair inside one `run`.

The callback returns `App_effect.t`, so business failures and stored-row decoding
failures both trigger rollback. Commit happens only after success. Exceptions and
cancellation also attempt rollback, and cleanup is awaited. A failed rollback
disconnects the connection; a typed rollback error takes precedence over the typed
operation error. Unexpected exceptions still propagate.

The scoped handle closes when the callback ends. An escaped repository fails when
it tries to use that handle. Concurrent queries on the scoped handle are serialized.
Do not start detached tasks or close the scoped database: the outer scope owns its
connection and pool. Nested transaction scopes are explicitly rejected; operations
that already start their own transaction (such as workspace default-project
provisioning) cannot be nested under another scope.

`with_transaction` remains the raw-connection adapter for existing query batches;
it delegates to the same transaction lifecycle. Keep the choice to open a
transaction in the use case, not in HTTP middleware.

The [PostgreSQL integration test](../../test/integration/transaction_test.ml) constructs
independent readers and writers with one scope and checks commit, rollback,
cancellation, nesting rejection, and escaped handles. It uses only a temporary table.
The [workspace transaction test](../../test/workspace_transaction_test.ml) pins the
service composition in memory: a failed membership write leaves neither a team nor a
project.

```sh
DATABASE_URL=postgresql://localhost/orest_test make test-transactions
```

CI runs this test in its PostgreSQL job. The database-independent lifecycle tests
also run in `make check`.

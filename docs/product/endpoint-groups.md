# Endpoint groups

An `Endpoint.group` supplies a shared route prefix, error policy, and tags to
endpoint builders. Authentication stays explicit on every endpoint, so its
policy still determines the type of `Handler_context.auth`.

## Declare defaults once

```ocaml
let registry =
  Endpoint.group ~prefix:[ "api"; "projects" ] ~tags:[ "Registry" ] ()
```

Prefixes are lists of literal segments. Use `[ "api"; "projects" ]`, not
`[ "/api/projects" ]`. Empty segments, segments containing `/`, and segments
starting with `:` raise `Invalid_argument` when the group is constructed.
Omitted options default to an empty prefix, no tags, and the framework's default
error policy.

## Build routes relative to the group

```ocaml
let project_id =
  Route.param ~name:"project" ~description:"Project identifier" Request_decoder.Codec.int64

let entry_id =
  Route.param ~name:"id" ~description:"Entry identifier" Request_decoder.Codec.int64

let get_entry ~auth service =
  Endpoint.Json.get ~group:registry
    Route.(root /: project_id / "entries" /: entry_id)
    (fun project id context ->
      service.get
        ~actor:(user_id (Handler_context.auth context))
        ~project_id:project (Entry_id.of_int64 id))
    ~auth:auth.required ~request:Endpoint.no_request
    ~summary:"Get an entry" ~operation_id:"getProjectRegistryEntry"
    ~response:
      (Endpoint.json_response ~description:"Entry"
         Registry_dto.entry_detail_codec)
```

The final route is `/api/projects/:project/entries/:id`; its OpenAPI path is
`/api/projects/{project}/entries/{id}`. The handler receives the same typed path
parameters as it would with an explicitly written full route. `Route.root` alone
selects the group's base path.

See the [registry controller](../../lib/web/registry/registry_controller.ml)
for the complete implementation, including optional and required authentication,
request bodies, and no-content responses.

## Override defaults per endpoint

Every `Endpoint.Json` builder and `Endpoint.No_content.delete` accepts `~group`.
Their existing `~tags` and `~policy` arguments take precedence over group defaults:

| Endpoint argument | Behavior |
| --- | --- |
| No `~tags` | Inherit the group's tags |
| `~tags:[ "Favorites" ]` | Replace the group's tags |
| `~tags:[]` | Clear the group's tags |
| No `~policy` | Inherit the group's error policy |
| `~policy:another_policy` | Replace the group's policy |

The prefix always applies. To create an endpoint outside that prefix, omit
`~group` and supply its full route. Groups do not introduce nested registration,
authentication defaults, or middleware scopes.

## Validation and compatibility

Prefixing happens before endpoint compilation. Routing, typed parameter decoding,
and OpenAPI metadata therefore use the same complete route. Duplicate-route and
operation-id checks still run when endpoints are assembled through
`Endpoint.contracts`, `Endpoint.dream_routes`, or `Server`.

For example, a grouped GET on `Route.(root /: project_id)` conflicts with a
standalone GET on `Route.(root / "api" / "projects" /: project_id)` when they are
registered together.

Existing endpoints without `~group` retain their behavior. Group prefixes contain
only static segments; declare typed path parameters on the endpoint's relative
route. `Route.prefix` is also available if only typed route prefixing is needed.

Run the [focused regression suite](../../lib/web/framework/test/group_test.ml):

```sh
make test TEST=group_test
```

See also [JSON error policies and codecs](error-policies-and-codecs.md).

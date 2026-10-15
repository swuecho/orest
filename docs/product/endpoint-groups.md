# Endpoint groups

A `Group.make` supplies shared tags and an error policy to endpoint builders. It does
not touch routes or authentication: a shared path prefix is a `Route.scope`, and
authentication stays explicit on every endpoint, so its policy still determines the
type of the handler's context argument.

## Declare defaults once

```ocaml
let registry = Group.make ~tags:[ "Registry" ] ()
```

Omitted options default to no tags and the framework's default error policy.

## Scope routes under a shared prefix

```ocaml
let project_id =
  Route.param ~name:"project" ~description:"Project identifier" Scalar_codec.int64

let entry_id =
  Route.param ~name:"id" ~description:"Entry identifier" Scalar_codec.int64

let project route = Route.scope Route.(root / "api" / "projects" /: project_id) route

let get_entry ~auth service =
  Endpoint.get ~auth ~group:registry
    (project Route.(root / "entries" /: entry_id))
    (fun project id actor _ ->
      service.get ~actor ~project_id:project (Entry_id.of_int64 id))
    ~summary:"Get an entry" ~operation_id:"getProjectRegistryEntry"
    ~response:
      (Response.json ~description:"Entry" Registry_dto.entry_detail_codec)
```

The final route is `/api/projects/:project/entries/:id`; its OpenAPI path is
`/api/projects/{project}/entries/{id}`. The prefix's parameter becomes the handler's
first argument. The prefix is a function rather than a value so that its route type
stays polymorphic; `Route.scope` documents why.

See the [registry controller](../../lib/web/registry/registry_controller.ml)
for the complete implementation, including request bodies and no-content responses.

## Override defaults per endpoint

Every `Endpoint` builder accepts `~group`. Its own `~tags` and `~policy` arguments take
precedence over the group's:

| Endpoint argument | Behavior |
| --- | --- |
| No `~tags` | Inherit the group's tags |
| `~tags:[ "Favorites" ]` | Replace the group's tags |
| `~tags:[]` | Clear the group's tags |
| No `~policy` | Inherit the group's error policy |
| `~policy:another_policy` | Replace the group's policy |

Groups do not introduce nested registration, authentication defaults, or middleware
scopes.

## Validation

Duplicate-route and operation-id checks run when endpoints are assembled through
`Endpoint.contracts`, `Endpoint.dream_routes`, or `Server`, on the complete route.
For example, a GET on `project Route.root` conflicts with a GET on
`Route.(root / "api" / "projects" /: project_id)` when they are registered together.

Run the [focused regression suite](../../orest-web/test/group_test.ml):

```sh
make test TEST=group_test
```

See also [JSON error policies and codecs](error-policies-and-codecs.md).

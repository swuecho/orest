# Endpoint groups

An `Endpoint.group` supplies a shared route prefix, error policy, and tags to
endpoint builders. Authentication stays explicit on every endpoint, so its
policy still determines the type of `Handler_context.auth`.

## Declare defaults once

```ocaml
let articles =
  Endpoint.group ~prefix:[ "api"; "articles" ] ~tags:[ "Articles" ]
    ~policy:Realworld_endpoint.policy ()
```

Prefixes are lists of literal segments. Use `[ "api"; "articles" ]`, not
`[ "/api/articles" ]`. Empty segments, segments containing `/`, and segments
starting with `:` raise `Invalid_argument` when the group is constructed.
Omitted options default to an empty prefix, no tags, and the framework's default
error policy.

## Build routes relative to the group

```ocaml
let slug = Realworld_endpoint.slug

let get_article ~auth service =
  Endpoint.Json.get ~group:articles
    Route.(root /: slug)
    (fun slug context ->
      service.Realworld_article_service.get
        ~viewer_id:
          (Realworld_endpoint.optional_user_id (Handler_context.auth context))
        slug)
    ~auth:auth.Authentication.optional ~request:Endpoint.no_request
    ~summary:"Get an article" ~operation_id:"getArticle"
    ~response:
      (Endpoint.json_response ~description:"Article"
         Realworld_article_dto.response_codec)
```

The final route is `/api/articles/:slug`; its OpenAPI path is
`/api/articles/{slug}`. The handler receives the same typed slug as it would
with an explicitly written full route. `Route.root` alone selects the group's
base path; `Route.(root / "feed")` selects `/api/articles/feed`.

See the [articles controller](../../lib/web/realworld/realworld_article_controller.ml)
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

The articles controller uses `~tags:[ "Favorites" ]` for favorite and unfavorite
operations, preserving their existing documentation category.

The prefix always applies. To create an endpoint outside that prefix, omit
`~group` and supply its full route. Groups do not introduce nested registration,
authentication defaults, or middleware scopes.

## Validation and compatibility

Prefixing happens before endpoint compilation. Routing, typed parameter decoding,
and OpenAPI metadata therefore use the same complete route. Duplicate-route and
operation-id checks still run when endpoints are assembled through
`Endpoint.contracts`, `Endpoint.dream_routes`, or `Server`.

For example, a grouped GET on `Route.(root /: slug)` conflicts with a standalone
GET on `Route.(root / "api" / "articles" /: slug)` when they are registered together.

Existing endpoints without `~group` retain their behavior. Group prefixes contain
only static segments; declare typed path parameters on the endpoint's relative
route. `Route.prefix` is also available if only typed route prefixing is needed.

Run the [focused regression suite](../../lib/web/framework/test/group_test.ml):

```sh
make test TEST=group_test
```

See also [JSON error policies and codecs](error-policies-and-codecs.md).

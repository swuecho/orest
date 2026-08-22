module Endpoint = Realworld_endpoint

let user_id (user : Realworld.user) = user.id

let routes ~authenticate (service : Realworld_profile_service.t) =
  let get =
    Endpoint.optional_user authenticate
    @@ fun viewer ->
    Endpoint.param "username" Username.parse
    @@ fun username request ->
    Endpoint.respond request Realworld_profile_dto.response
      (service.get ~viewer_id:(Option.map user_id viewer) username)
  in
  let change_follow follow =
    Endpoint.required_user authenticate
    @@ fun user ->
    Endpoint.param "username" Username.parse
    @@ fun username request ->
    let operation = if follow then service.follow else service.unfollow in
    Endpoint.respond request Realworld_profile_dto.response
      (operation ~follower_id:user.id username)
  in
  [ Dream.get "/api/profiles/:username" get;
    Dream.post "/api/profiles/:username/follow" (change_follow true);
    Dream.delete "/api/profiles/:username/follow" (change_follow false) ]

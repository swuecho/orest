module Endpoint = Realworld_endpoint

let user_id (user : Realworld.user) = user.id

let routes ~authenticate (service : Realworld_profile_service.t) =
  let get =
    Endpoint.optional_user authenticate
    @@ fun viewer request ->
    Endpoint.respond request Realworld_dto.profile_response
      (service.get ~viewer_id:(Option.map user_id viewer)
         (Dream.param request "username"))
  in
  let change_follow follow =
    Endpoint.required_user authenticate
    @@ fun user request ->
    let operation = if follow then service.follow else service.unfollow in
    Endpoint.respond request Realworld_dto.profile_response
      (operation ~follower_id:user.id (Dream.param request "username"))
  in
  [ Dream.get "/api/profiles/:username" get;
    Dream.post "/api/profiles/:username/follow" (change_follow true);
    Dream.delete "/api/profiles/:username/follow" (change_follow false) ]

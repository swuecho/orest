module Handler = Realworld_handler

let user_id (user : Realworld.user) = user.id

let endpoints ~authenticate (service : Realworld_profile_service.t) =
  let get =
    Handler.optional_user authenticate
    @@ fun viewer ->
    Handler.param "username" Username.parse
    @@ fun username request ->
    Handler.respond request Realworld_profile_dto.response
      (service.get ~viewer_id:(Option.map user_id viewer) username)
  in
  let change_follow follow =
    Handler.required_user authenticate
    @@ fun user ->
    Handler.param "username" Username.parse
    @@ fun username request ->
    let operation = if follow then service.follow else service.unfollow in
    Handler.respond request Realworld_profile_dto.response
      (operation ~follower_id:user.id username)
  in
  let username =
    Endpoint.parameter ~location:`Path ~name:"username" ~required:true
      Endpoint.string_schema
  in
  let response status description =
    Endpoint.response ~status ~description ~schema:Realworld_schema.profile_response ()
  in
  let errors = Endpoint.standard_error_responses in
  [ Endpoint.get "/api/profiles/:username" get ~tags:[ "Profiles" ]
      ~summary:"Get a profile" ~operation_id:"getProfile"
      ~security:Endpoint.Optional_token ~parameters:[ username ]
      ~responses:(response "200" "Profile" :: errors);
    Endpoint.post "/api/profiles/:username/follow" (change_follow true)
      ~tags:[ "Profiles" ] ~summary:"Follow a user" ~operation_id:"followUser"
      ~security:Endpoint.Required_token ~parameters:[ username ]
      ~responses:(response "200" "Followed profile" :: errors);
    Endpoint.delete "/api/profiles/:username/follow" (change_follow false)
      ~tags:[ "Profiles" ] ~summary:"Unfollow a user" ~operation_id:"unfollowUser"
      ~security:Endpoint.Required_token ~parameters:[ username ]
      ~responses:(response "200" "Unfollowed profile" :: errors) ]

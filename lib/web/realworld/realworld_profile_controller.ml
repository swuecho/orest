let username_request =
  Parameter.path ~name:"username"
    (Parameter.Codec.make ~schema:Endpoint.string_schema Username.parse)
  |> Request_decoder.parameter

let endpoints ~authenticate (service : Realworld_profile_service.t) =
  let get context =
    let viewer = Handler_context.auth context in
    let username = Handler_context.params context in
    service.get ~viewer_id:(Realworld_endpoint.optional_user_id viewer) username
  in
  let change_follow follow context =
    let authenticated = Handler_context.auth context in
    let username = Handler_context.params context in
    let operation = if follow then service.follow else service.unfollow in
    operation ~follower_id:(Realworld_endpoint.user_id authenticated) username
  in
  let profile_response description =
    Endpoint.json_response ~description Realworld_profile_dto.response_codec
  in
  let policy = Realworld_endpoint.policy in
  [
    Endpoint.Json.get "/api/profiles/:username" get ~tags:[ "Profiles" ]
      ~summary:"Get a profile" ~operation_id:"getProfile"
      ~auth:(Realworld_endpoint.optional authenticate)
      ~request:username_request ~response:(profile_response "Profile") ~policy;
    Endpoint.Json.post_result "/api/profiles/:username/follow" (change_follow true)
      ~tags:[ "Profiles" ] ~summary:"Follow a user" ~operation_id:"followUser"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:username_request
      ~response:(profile_response "Followed profile")
      ~policy;
    Endpoint.Json.delete "/api/profiles/:username/follow" (change_follow false)
      ~tags:[ "Profiles" ] ~summary:"Unfollow a user" ~operation_id:"unfollowUser"
      ~auth:(Realworld_endpoint.required authenticate)
      ~request:username_request
      ~response:(profile_response "Unfollowed profile")
      ~policy;
  ]

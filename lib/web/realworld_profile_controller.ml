let username_request =
  Parameter.path ~name:"username"
    (Parameter.Codec.make ~schema:Endpoint.string_schema Username.parse)
  |> Request_decoder.parameter

let endpoints ~authenticate (service : Realworld_profile_service.t) =
  let get context =
    let viewer = Handler_context.auth context in
    let username = Handler_context.params context in
    service.get ~viewer_id:(Realworld_auth.optional_user_id viewer) username
  in
  let change_follow follow context =
    let authenticated = Handler_context.auth context in
    let username = Handler_context.params context in
    let operation = if follow then service.follow else service.unfollow in
    operation ~follower_id:(Realworld_auth.user_id authenticated) username
  in
  let profile_response description =
    Endpoint.json_response ~description Realworld_profile_dto.response_codec
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  [
    Endpoint.Json.get "/api/profiles/:username" get ~tags:[ "Profiles" ]
      ~summary:"Get a profile" ~operation_id:"getProfile"
      ~auth:(Realworld_auth.optional authenticate)
      ~request:username_request ~response:(profile_response "Profile")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.post_result "/api/profiles/:username/follow" (change_follow true)
      ~tags:[ "Profiles" ] ~summary:"Follow a user" ~operation_id:"followUser"
      ~auth:(Realworld_auth.required authenticate)
      ~request:username_request
      ~response:(profile_response "Followed profile")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.delete "/api/profiles/:username/follow" (change_follow false)
      ~tags:[ "Profiles" ] ~summary:"Unfollow a user" ~operation_id:"unfollowUser"
      ~auth:(Realworld_auth.required authenticate)
      ~request:username_request
      ~response:(profile_response "Unfollowed profile")
      ~error_responses:errors ~respond_error;
  ]

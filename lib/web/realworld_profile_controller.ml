let endpoints ~authenticate (service : Realworld_profile_service.t) =
  let get viewer request =
    let open Lwt_result.Syntax in
    let* username = Realworld_http.path "username" Username.parse request in
    service.get ~viewer_id:(Realworld_auth.optional_user_id viewer) username
  in
  let change_follow follow authenticated request =
    let open Lwt_result.Syntax in
    let* username = Realworld_http.path "username" Username.parse request in
    let operation = if follow then service.follow else service.unfollow in
    operation ~follower_id:(Realworld_auth.user_id authenticated) username
  in
  let username =
    Endpoint.parameter ~location:`Path ~name:"username" ~required:true
      Endpoint.string_schema
  in
  let profile_response description =
    Endpoint.json_response ~description
      ~schema:Realworld_profile_dto.response_openapi_schema
      Realworld_profile_dto.response
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  [
    Endpoint.get_json_with_auth "/api/profiles/:username" get ~tags:[ "Profiles" ]
      ~summary:"Get a profile" ~operation_id:"getProfile"
      ~auth:(Realworld_auth.optional authenticate)
      ~parameters:[ username ] ~response:(profile_response "Profile")
      ~error_responses:errors ~respond_error;
    Endpoint.post_result_json_with_auth "/api/profiles/:username/follow"
      (change_follow true) ~tags:[ "Profiles" ] ~summary:"Follow a user"
      ~operation_id:"followUser"
      ~auth:(Realworld_auth.required authenticate)
      ~parameters:[ username ]
      ~response:(profile_response "Followed profile")
      ~error_responses:errors ~respond_error;
    Endpoint.delete_json_with_auth "/api/profiles/:username/follow"
      (change_follow false) ~tags:[ "Profiles" ] ~summary:"Unfollow a user"
      ~operation_id:"unfollowUser"
      ~auth:(Realworld_auth.required authenticate)
      ~parameters:[ username ]
      ~response:(profile_response "Unfollowed profile")
      ~error_responses:errors ~respond_error;
  ]

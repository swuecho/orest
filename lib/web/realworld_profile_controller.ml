let user_id (user : Realworld.user) = user.id

let endpoints ~authenticate (service : Realworld_profile_service.t) =
  let get request =
    let open Lwt_result.Syntax in
    let* viewer = Realworld_http.optional_user authenticate request in
    let* username =
      Realworld_handler.param_result "username" Username.parse request
    in
    service.get ~viewer_id:(Option.map user_id viewer) username
  in
  let change_follow follow request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user authenticate request in
    let* username =
      Realworld_handler.param_result "username" Username.parse request
    in
    let operation = if follow then service.follow else service.unfollow in
    operation ~follower_id:user.id username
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
    Endpoint.get_json "/api/profiles/:username" get ~tags:[ "Profiles" ]
      ~summary:"Get a profile" ~operation_id:"getProfile"
      ~security:Endpoint.Optional_token ~parameters:[ username ]
      ~response:(profile_response "Profile")
      ~error_responses:errors ~respond_error;
    Endpoint.post_result_json "/api/profiles/:username/follow"
      (change_follow true) ~tags:[ "Profiles" ] ~summary:"Follow a user"
      ~operation_id:"followUser" ~security:Endpoint.Required_token
      ~parameters:[ username ]
      ~response:(profile_response "Followed profile")
      ~error_responses:errors ~respond_error;
    Endpoint.delete_json "/api/profiles/:username/follow" (change_follow false)
      ~tags:[ "Profiles" ] ~summary:"Unfollow a user"
      ~operation_id:"unfollowUser" ~security:Endpoint.Required_token
      ~parameters:[ username ]
      ~response:(profile_response "Unfollowed profile")
      ~error_responses:errors ~respond_error;
  ]

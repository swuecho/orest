let endpoints (service : Realworld_user_service.t) =
  let login_body =
    Endpoint.validated_json_body
      ~schema:Realworld_user_dto.login_request_openapi_schema
      ~validate:Realworld_user_dto.validate_login
      Realworld_user_dto.login_request_of_yojson
  in
  let registration_body =
    Endpoint.validated_json_body
      ~schema:Realworld_user_dto.registration_request_openapi_schema
      ~validate:Realworld_user_dto.validate_registration
      Realworld_user_dto.registration_request_of_yojson
  in
  let update_body =
    Endpoint.validated_json_body
      ~schema:Realworld_user_dto.update_request_openapi_schema
      ~validate:Realworld_user_dto.validate_update
      Realworld_user_dto.update_request_of_yojson
  in
  let user_response ?status description =
    Endpoint.json_response ?status ~description
      ~schema:Realworld_user_dto.response_openapi_schema
      Realworld_user_dto.response_with_token
  in
  let login credentials _request = service.login credentials in
  let register registration _request = service.register registration in
  let current request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user service.authenticate request in
    let token = Option.value ~default:"" (Realworld_http.token request) in
    Lwt_result.return (user, token)
  in
  let update command request =
    let open Lwt_result.Syntax in
    let* user = Realworld_http.required_user service.authenticate request in
    service.update user.id command
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  [
    Endpoint.post_json "/api/users/login" login ~tags:[ "Users" ]
      ~summary:"Log in" ~operation_id:"loginUser" ~body:login_body
      ~response:(user_response "Authenticated user")
      ~error_responses:errors ~respond_error;
    Endpoint.post_json "/api/users" register ~tags:[ "Users" ]
      ~summary:"Register a user" ~operation_id:"registerUser"
      ~body:registration_body
      ~response:(user_response ~status:`Created "Registered user")
      ~error_responses:errors ~respond_error;
    Endpoint.get_json "/api/user" current ~tags:[ "Users" ]
      ~summary:"Get the current user" ~operation_id:"getCurrentUser"
      ~security:Endpoint.Required_token
      ~response:(user_response "Current user")
      ~error_responses:errors ~respond_error;
    Endpoint.put_json "/api/user" update ~tags:[ "Users" ]
      ~summary:"Update the current user" ~operation_id:"updateCurrentUser"
      ~security:Endpoint.Required_token ~body:update_body
      ~response:(user_response "Updated user")
      ~error_responses:errors ~respond_error;
  ]

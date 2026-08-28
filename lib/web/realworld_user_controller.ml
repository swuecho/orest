let endpoints (service : Realworld_user_service.t) =
  let user_response ?status description =
    Endpoint.json_response ?status ~description
      ~schema:Realworld_user_dto.response_openapi_schema
      Realworld_user_dto.response_with_token
  in
  let login () () credentials _request = service.login credentials in
  let register () () registration _request = service.register registration in
  let current authenticated _request =
    Lwt_result.return
      (Realworld_auth.user authenticated, Realworld_auth.encoded_token authenticated)
  in
  let update authenticated command _request =
    service.update (Realworld_auth.user_id authenticated) command
  in
  let errors = Endpoint.standard_error_responses in
  let respond_error = Realworld_http.respond_error in
  let respond_request_error = Realworld_http.respond_request_error in
  [
    Endpoint.Json.post "/api/users/login" login ~tags:[ "Users" ] ~summary:"Log in"
      ~operation_id:"loginUser" ~auth:Realworld_auth.public ~request:Endpoint.no_request
      ~body:Realworld_user_endpoint.login_body
      ~response:(user_response "Authenticated user")
      ~error_responses:errors ~respond_error ~respond_request_error;
    Endpoint.Json.post "/api/users" register ~tags:[ "Users" ]
      ~summary:"Register a user" ~operation_id:"registerUser"
      ~auth:Realworld_auth.public ~request:Endpoint.no_request
      ~body:Realworld_user_endpoint.registration_body
      ~response:(user_response ~status:`Created "Registered user")
      ~error_responses:errors ~respond_error ~respond_request_error;
    Endpoint.Json.get "/api/user"
      (fun authenticated () -> current authenticated)
      ~request:Endpoint.no_request ~tags:[ "Users" ] ~summary:"Get the current user"
      ~operation_id:"getCurrentUser"
      ~auth:(Realworld_auth.required service.authenticate)
      ~response:(user_response "Current user")
      ~error_responses:errors ~respond_error;
    Endpoint.Json.put "/api/user"
      (fun authenticated () -> update authenticated)
      ~request:Endpoint.no_request ~tags:[ "Users" ] ~summary:"Update the current user"
      ~operation_id:"updateCurrentUser"
      ~auth:(Realworld_auth.required service.authenticate)
      ~body:Realworld_user_endpoint.update_body
      ~response:(user_response "Updated user")
      ~error_responses:errors ~respond_error ~respond_request_error;
  ]

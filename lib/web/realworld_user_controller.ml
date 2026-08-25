module Handler = Realworld_handler

let endpoints (service : Realworld_user_service.t) =
  let login request =
    let open Lwt_result.Syntax in
    (let* body =
       Http.decode_body Realworld_user_dto.login_request_of_yojson request
     in
     let* credentials =
       Handler.validate_result
         (Realworld_user_validation.credentials ~email:body.user.email
            ~password:body.user.password)
     in
     service.login credentials)
    |> Handler.respond request Realworld_user_dto.response_with_token
  in
  let register request =
    let open Lwt_result.Syntax in
    (let* body =
       Http.decode_body Realworld_user_dto.registration_request_of_yojson
         request
     in
     let* registration =
       Handler.validate_result
         (Realworld_user_validation.registration ~email:body.user.email
            ~username:body.user.username ~password:body.user.password)
     in
     service.register registration)
    |> Handler.respond request ~status:`Created
         Realworld_user_dto.response_with_token
  in
  let current request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user service.authenticate request in
     let token = Option.value ~default:"" (Realworld_http.token request) in
     Lwt_result.return (user, token))
    |> Handler.respond request Realworld_user_dto.response_with_token
  in
  let update request =
    let open Lwt_result.Syntax in
    (let* user = Realworld_http.required_user service.authenticate request in
     let* validated_update =
       Handler.decode_and_validate_body
         Realworld_user_dto.update_request_of_yojson
         Realworld_user_dto.to_validated_update request
     in
     service.update user.id validated_update)
    |> Handler.respond request Realworld_user_dto.response_with_token
  in
  let errors = Endpoint.standard_error_responses in
  let ok status description schema =
    Endpoint.response ~status ~description ~schema ()
  in
  [
    Endpoint.post "/api/users/login" login ~tags:[ "Users" ] ~summary:"Log in"
      ~operation_id:"loginUser" ~request_schema:Realworld_schema.login_request
      ~responses:
        (ok "200" "Authenticated user" Realworld_schema.user_response :: errors);
    Endpoint.post "/api/users" register ~tags:[ "Users" ]
      ~summary:"Register a user" ~operation_id:"registerUser"
      ~request_schema:Realworld_schema.registration_request
      ~responses:
        (ok "201" "Registered user" Realworld_schema.user_response :: errors);
    Endpoint.get "/api/user" current ~tags:[ "Users" ]
      ~summary:"Get the current user" ~operation_id:"getCurrentUser"
      ~security:Endpoint.Required_token
      ~responses:
        (ok "200" "Current user" Realworld_schema.user_response :: errors);
    Endpoint.make ~meth:`PUT "/api/user" update ~tags:[ "Users" ]
      ~summary:"Update the current user" ~operation_id:"updateCurrentUser"
      ~security:Endpoint.Required_token
      ~request_schema:Realworld_schema.update_user_request
      ~responses:
        (ok "200" "Updated user" Realworld_schema.user_response :: errors);
  ]

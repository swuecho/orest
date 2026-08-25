module Handler = Realworld_handler

let endpoints (service : Realworld_user_service.t) =
  (* Step 1: expand all helper behavior into ordinary control flow. *)
  let _login_step_1_control_flow request =
    let open Lwt.Syntax in
    let* decoded =
      Http.decode_body Realworld_user_dto.login_request_of_yojson request
    in
    match decoded with
    | Error error -> Realworld_http.respond_error request error
    | Ok body ->
        let validated =
          Realworld_user_validation.credentials
            ~email:body.user.email ~password:body.user.password
        in
        (match validated with
        | Error errors ->
            Realworld_http.respond_error request
              (App_error.Invalid_input errors)
        | Ok credentials ->
            let* result = service.login credentials in
            match result with
            | Error error -> Realworld_http.respond_error request error
            | Ok (user, token) ->
                Http.json (Realworld_user_dto.response user token))
  in
  (* A monadic version: [let*] unwraps successful asynchronous results and
     stops at the first error. *)
  let _login_with_let_star request =
    let open Lwt_result.Syntax in
    (let* body =
       Http.decode_body Realworld_user_dto.login_request_of_yojson request
     in
     match
       Realworld_user_validation.credentials
         ~email:body.user.email ~password:body.user.password
     with
     | Error errors ->
         errors |> App_error.invalid_input |> Lwt_result.fail
     | Ok credentials -> service.login credentials)
    |> Handler.respond request Realworld_user_dto.response_with_token
  in
  (* Step 2: introduce the endpoint helpers. Every request parameter and
     application remains explicit. *)
  let _login_step_2_helpers request =
    Handler.decode Realworld_user_dto.login_request_of_yojson
      (fun body request ->
        Handler.validate
          (Realworld_user_validation.credentials
             ~email:body.user.email ~password:body.user.password)
          (fun credentials request ->
            Handler.respond request
              (fun (user, token) -> Realworld_user_dto.response user token)
              (service.login credentials))
          request)
      request
  in
  (* Step 3: make the returned validation handler visible. Decode passes its
     request to this handler after the body continuation returns it. *)
  let _login_step_3_return_validation_handler request =
    Handler.decode Realworld_user_dto.login_request_of_yojson
      (fun body ->
        let validation_handler request =
          Handler.validate
            (Realworld_user_validation.credentials
               ~email:body.user.email ~password:body.user.password)
            (fun credentials request ->
              Handler.respond request
                (fun (user, token) -> Realworld_user_dto.response user token)
                (service.login credentials))
            request
        in
        validation_handler)
      request
  in
  (* Step 4: inline [validation_handler], leaving Handler.validate partially
     applied and waiting for the request that decode will pass to it. *)
  let _login_step_4_partial_inner_request request =
    Handler.decode Realworld_user_dto.login_request_of_yojson
      (fun body ->
        Handler.validate
          (Realworld_user_validation.credentials
             ~email:body.user.email ~password:body.user.password)
          (fun credentials request ->
            Handler.respond request
              (fun (user, token) -> Realworld_user_dto.response user token)
              (service.login credentials)))
      request
  in
  (* Step 5: omit the outer request too. Handler.decode now returns the final
     Dream request handler. *)
  let _login_step_5_partial_outer_request =
    Handler.decode Realworld_user_dto.login_request_of_yojson (fun body ->
        Handler.validate
          (Realworld_user_validation.credentials
             ~email:body.user.email ~password:body.user.password)
          (fun credentials request ->
            Handler.respond request
              (fun (user, token) -> Realworld_user_dto.response user token)
              (service.login credentials)))
  in
  (* Step 6: replace the nested parentheses with low-precedence [@@]. This is
     the concise production form registered with Dream below. *)
  let login =
    Handler.decode Realworld_user_dto.login_request_of_yojson
    @@ fun body ->
    Handler.validate
      (Realworld_user_validation.credentials
         ~email:body.user.email ~password:body.user.password)
    @@ fun credentials request ->
    Handler.respond request
      (fun (user, token) -> Realworld_user_dto.response user token)
      (service.login credentials)
  in
  let register =
    Handler.decode Realworld_user_dto.registration_request_of_yojson
    @@ fun body ->
    Handler.validate
      (Realworld_user_validation.registration ~email:body.user.email
         ~username:body.user.username ~password:body.user.password)
    @@ fun registration request ->
    Handler.respond request ~status:`Created
      (fun (user, token) -> Realworld_user_dto.response user token)
      (service.register registration)
  in
  let current =
    Handler.required_user service.authenticate
    @@ fun user request ->
    let token = Option.value ~default:"" (Realworld_http.token request) in
    Http.json (Realworld_user_dto.response user token)
  in
  let update request =
    let open Lwt_result.Syntax in
    (let* user =
       Realworld_http.required_user service.authenticate request
     in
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
  [ Endpoint.post "/api/users/login" login ~tags:[ "Users" ]
      ~summary:"Log in" ~operation_id:"loginUser"
      ~request_schema:Realworld_schema.login_request
      ~responses:(ok "200" "Authenticated user" Realworld_schema.user_response :: errors);
    Endpoint.post "/api/users" register ~tags:[ "Users" ]
      ~summary:"Register a user" ~operation_id:"registerUser"
      ~request_schema:Realworld_schema.registration_request
      ~responses:(ok "201" "Registered user" Realworld_schema.user_response :: errors);
    Endpoint.get "/api/user" current ~tags:[ "Users" ]
      ~summary:"Get the current user" ~operation_id:"getCurrentUser"
      ~security:Endpoint.Required_token
      ~responses:(ok "200" "Current user" Realworld_schema.user_response :: errors);
    Endpoint.make ~meth:`PUT "/api/user" update ~tags:[ "Users" ]
      ~summary:"Update the current user" ~operation_id:"updateCurrentUser"
      ~security:Endpoint.Required_token
      ~request_schema:Realworld_schema.update_user_request
      ~responses:(ok "200" "Updated user" Realworld_schema.user_response :: errors) ]

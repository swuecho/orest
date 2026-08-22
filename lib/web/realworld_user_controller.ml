module Endpoint = Realworld_endpoint

let routes (service : Realworld_user_service.t) =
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
  (* A monadic version: this local [let*] unwraps successful asynchronous
     results and stops at the first error. *)
  let _login_with_let_star request =
    let ( let* ) operation next =
      Lwt.bind operation (function
        | Ok value -> next value
        | Error error -> Lwt.return (Error error))
    in
    let operation =
      let* body =
        Http.decode_body Realworld_user_dto.login_request_of_yojson request
      in
      let validation =
        Realworld_user_validation.credentials
          ~email:body.user.email ~password:body.user.password
        |> Result.map_error (fun errors -> App_error.Invalid_input errors)
        |> Lwt.return
      in
      let* credentials = validation in
      service.login credentials
    in
    Endpoint.respond request
      (fun (user, token) -> Realworld_user_dto.response user token)
      operation
  in
  (* Step 2: introduce the endpoint helpers. Every request parameter and
     application remains explicit. *)
  let _login_step_2_helpers request =
    Endpoint.decode Realworld_user_dto.login_request_of_yojson
      (fun body request ->
        Endpoint.validate
          (Realworld_user_validation.credentials
             ~email:body.user.email ~password:body.user.password)
          (fun credentials request ->
            Endpoint.respond request
              (fun (user, token) -> Realworld_user_dto.response user token)
              (service.login credentials))
          request)
      request
  in
  (* Step 3: make the returned validation handler visible. Decode passes its
     request to this handler after the body continuation returns it. *)
  let _login_step_3_return_validation_handler request =
    Endpoint.decode Realworld_user_dto.login_request_of_yojson
      (fun body ->
        let validation_handler request =
          Endpoint.validate
            (Realworld_user_validation.credentials
               ~email:body.user.email ~password:body.user.password)
            (fun credentials request ->
              Endpoint.respond request
                (fun (user, token) -> Realworld_user_dto.response user token)
                (service.login credentials))
            request
        in
        validation_handler)
      request
  in
  (* Step 4: inline [validation_handler], leaving Endpoint.validate partially
     applied and waiting for the request that decode will pass to it. *)
  let _login_step_4_partial_inner_request request =
    Endpoint.decode Realworld_user_dto.login_request_of_yojson
      (fun body ->
        Endpoint.validate
          (Realworld_user_validation.credentials
             ~email:body.user.email ~password:body.user.password)
          (fun credentials request ->
            Endpoint.respond request
              (fun (user, token) -> Realworld_user_dto.response user token)
              (service.login credentials)))
      request
  in
  (* Step 5: omit the outer request too. Endpoint.decode now returns the final
     Dream request handler. *)
  let _login_step_5_partial_outer_request =
    Endpoint.decode Realworld_user_dto.login_request_of_yojson (fun body ->
        Endpoint.validate
          (Realworld_user_validation.credentials
             ~email:body.user.email ~password:body.user.password)
          (fun credentials request ->
            Endpoint.respond request
              (fun (user, token) -> Realworld_user_dto.response user token)
              (service.login credentials)))
  in
  (* Step 6: replace the nested parentheses with low-precedence [@@]. This is
     the concise production form registered with Dream below. *)
  let login =
    Endpoint.decode Realworld_user_dto.login_request_of_yojson
    @@ fun body ->
    Endpoint.validate
      (Realworld_user_validation.credentials
         ~email:body.user.email ~password:body.user.password)
    @@ fun credentials request ->
    Endpoint.respond request
      (fun (user, token) -> Realworld_user_dto.response user token)
      (service.login credentials)
  in
  let register =
    Endpoint.decode Realworld_user_dto.registration_request_of_yojson
    @@ fun body ->
    Endpoint.validate
      (Realworld_user_validation.registration ~email:body.user.email
         ~username:body.user.username ~password:body.user.password)
    @@ fun registration request ->
    Endpoint.respond request ~status:`Created
      (fun (user, token) -> Realworld_user_dto.response user token)
      (service.register registration)
  in
  let current =
    Endpoint.required_user service.authenticate
    @@ fun user request ->
    let token = Option.value ~default:"" (Realworld_http.token request) in
    Http.json (Realworld_user_dto.response user token)
  in
  let update =
    Endpoint.required_user service.authenticate
    @@ fun user ->
    Endpoint.decode Realworld_user_dto.update_request_of_yojson
    @@ fun body ->
    let update = body.user in
    let nullable = function
      | Realworld_user_dto.Absent -> None
      | Realworld_user_dto.Present value -> Some value
    in
    Endpoint.validate
      (Realworld_user_validation.update ~email:update.email
         ~username:update.username ~password:update.password
         ~bio:(nullable update.bio) ~image:(nullable update.image))
    @@ fun command request ->
    Endpoint.respond request
      (fun (user, token) -> Realworld_user_dto.response user token)
      (service.update user.id command)
  in
  [ Dream.post "/api/users/login" login;
    Dream.post "/api/users" register;
    Dream.get "/api/user" current;
    Dream.put "/api/user" update ]

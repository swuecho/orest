(* HTTP delivery for accounts: registration, login, and the current user. The
   endpoints keep their historical paths ([POST /api/users], [POST /api/users/login],
   [GET|PUT /api/user]) and operation ids so existing clients keep working; the error
   body is the framework's standard [{ error, details }] format. *)

type authentication = Account.t Authentication.scheme

let endpoints ~(auth : authentication) (service : Account_service.t) =
  let user_response ?status description =
    Endpoint.json_response ?status ~description Account_dto.response_codec
  in
  let login context = service.login (Handler_context.body context) in
  let register context = service.register (Handler_context.body context) in
  let current context =
    let authenticated = Handler_context.auth context in
    App_effect.return
      ( Authentication.principal authenticated,
        Authentication.encoded_token authenticated )
  in
  let update context =
    let authenticated = Handler_context.auth context in
    let command = Handler_context.body context in
    service.update (Authentication.principal authenticated).Account.id command
  in
  [
    Endpoint.Json.post
      Route.(root / "api" / "users" / "login")
      login ~tags:[ "Account" ] ~summary:"Log in" ~operation_id:"loginUser"
      ~auth:Authentication.public ~request:Endpoint.no_request
      ~body:Account_dto.login_codec
      ~response:(user_response "Authenticated user");
    Endpoint.Json.post
      Route.(root / "api" / "users")
      register ~tags:[ "Account" ] ~summary:"Register a user"
      ~operation_id:"registerUser" ~auth:Authentication.public
      ~request:Endpoint.no_request ~body:Account_dto.registration_codec
      ~response:(user_response ~status:`Created "Registered user");
    Endpoint.Json.get
      Route.(root / "api" / "user")
      current ~tags:[ "Account" ] ~summary:"Get the current user"
      ~operation_id:"getCurrentUser" ~auth:auth.required ~request:Endpoint.no_request
      ~response:(user_response "Current user");
    Endpoint.Json.put
      Route.(root / "api" / "user")
      update ~tags:[ "Account" ] ~summary:"Update the current user"
      ~operation_id:"updateCurrentUser" ~auth:auth.required ~request:Endpoint.no_request
      ~body:Account_dto.update_codec
      ~response:(user_response "Updated user");
  ]

let routes ~auth ~service = endpoints ~auth service |> Endpoint.dream_routes

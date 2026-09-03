let endpoints (service : Realworld_user_service.t) =
  let user_response ?status description =
    Endpoint.json_response ?status ~description Realworld_user_dto.response_codec
  in
  let login context = service.login (Handler_context.body context) in
  let register context = service.register (Handler_context.body context) in
  let current context =
    let authenticated = Handler_context.auth context in
    App_effect.return
      ( Realworld_endpoint.user authenticated,
        Realworld_endpoint.encoded_token authenticated )
  in
  let update context =
    let authenticated = Handler_context.auth context in
    let command = Handler_context.body context in
    service.update (Realworld_endpoint.user_id authenticated) command
  in
  let policy = Realworld_endpoint.policy in
  [
    Endpoint.Json.post
      Route.(root / "api" / "users" / "login")
      login ~tags:[ "Users" ] ~summary:"Log in" ~operation_id:"loginUser"
      ~auth:Realworld_endpoint.public ~request:Endpoint.no_request
      ~body:Realworld_user_endpoint.login_body
      ~response:(user_response "Authenticated user")
      ~policy;
    Endpoint.Json.post
      Route.(root / "api" / "users")
      register ~tags:[ "Users" ] ~summary:"Register a user" ~operation_id:"registerUser"
      ~auth:Realworld_endpoint.public ~request:Endpoint.no_request
      ~body:Realworld_user_endpoint.registration_body
      ~response:(user_response ~status:`Created "Registered user")
      ~policy;
    Endpoint.Json.get
      Route.(root / "api" / "user")
      current ~request:Endpoint.no_request ~tags:[ "Users" ]
      ~summary:"Get the current user" ~operation_id:"getCurrentUser"
      ~auth:(Realworld_endpoint.required service.authenticate)
      ~response:(user_response "Current user")
      ~policy;
    Endpoint.Json.put
      Route.(root / "api" / "user")
      update ~request:Endpoint.no_request ~tags:[ "Users" ]
      ~summary:"Update the current user" ~operation_id:"updateCurrentUser"
      ~auth:(Realworld_endpoint.required service.authenticate)
      ~body:Realworld_user_endpoint.update_body
      ~response:(user_response "Updated user")
      ~policy;
  ]

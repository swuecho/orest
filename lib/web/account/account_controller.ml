(* HTTP delivery for accounts: registration, login, and the current user. The
   endpoints keep their historical paths ([POST /api/users], [POST /api/users/login],
   [GET|PUT /api/user]) and operation ids so existing clients keep working; the error
   body is the framework's standard [{ error, details }] format. *)

type authentication = Account.t Authentication.scheme

let endpoints ~(auth : authentication) (service : Account_service.t) =
  let user_response ?status description =
    Response.json ?status ~description Account_dto.response_codec
  in
  let login _ credentials = Account_service.login service credentials in
  let register _ registration = Account_service.register service registration in
  let current authenticated () =
    App_effect.return
      ( Authentication.principal authenticated,
        Authentication.encoded_token authenticated )
  in
  let update authenticated command =
    Account_service.update service (Authentication.principal authenticated).Account.id
      command
  in
  [
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~tags:[ "Account" ] ~summary:"Log in" ~operation_id:"loginUser"
         ~body:Account_dto.login_codec
         ~response:(user_response "Authenticated user")
         ~security:Authentication.Security.public
         Route.(root / "api" / "users" / "login"))
      login;
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~tags:[ "Account" ] ~summary:"Register a user"
         ~operation_id:"registerUser" ~body:Account_dto.registration_codec
         ~response:(user_response ~status:`Created "Registered user")
         ~security:Authentication.Security.public
         Route.(root / "api" / "users"))
      register;
    Endpoint.implement ~auth:auth.required
      (Spec.get ~tags:[ "Account" ] ~summary:"Get the current user"
         ~operation_id:"getCurrentUser"
         ~response:(user_response "Current user")
         ~security:(Authentication.security auth.required)
         Route.(root / "api" / "user"))
      current;
    Endpoint.implement ~auth:auth.required
      (Spec.put ~tags:[ "Account" ] ~summary:"Update the current user"
         ~operation_id:"updateCurrentUser" ~body:Account_dto.update_codec
         ~response:(user_response "Updated user")
         ~security:(Authentication.security auth.required)
         Route.(root / "api" / "user"))
      update;
  ]

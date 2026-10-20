(* HTTP delivery for accounts: registration, login, and the current user. The
   endpoints keep their historical paths ([POST /api/users], [POST /api/users/login],
   [GET|PUT /api/user]) and operation ids so existing clients keep working; the error
   body is the framework's standard [{ error, details }] format. *)

type authentication = Account.t Authentication.scheme

let endpoints ~(auth : authentication) (service : Account_service.t) =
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
    Endpoint.implement ~auth:Authentication.public (Account_api.login_user ()) login;
    Endpoint.implement ~auth:Authentication.public
      (Account_api.register_user ())
      register;
    Endpoint.implement ~auth:auth.required (Account_api.get_current_user ()) current;
    Endpoint.implement ~auth:auth.required (Account_api.update_current_user ()) update;
  ]

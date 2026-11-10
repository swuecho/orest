(* HTTP delivery for accounts: registration, login, and the current user. The
   endpoints keep their historical paths ([POST /api/users], [POST /api/users/login],
   [GET|PUT /api/user]) and operation ids so existing clients keep working; the error
   body is the framework's standard [{ error, details }] format. *)

type authentication = Account.t Authentication.scheme

let public (_ : authentication) = Authentication.public
let required (scheme : authentication) = scheme.required

let endpoints () : (authentication, Account_service.t) Endpoint.deferred list =
  let login service _ credentials = Account_service.login service credentials in
  let register service _ registration = Account_service.register service registration in
  let current _service authenticated () =
    App_effect.return
      ( Authentication.principal authenticated,
        Authentication.encoded_token authenticated )
  in
  let update service authenticated command =
    Account_service.update service (Authentication.principal authenticated).Account.id
      command
  in
  [
    Endpoint.defer ~auth:public (Account_api.login_user ()) login;
    Endpoint.defer ~auth:public (Account_api.register_user ()) register;
    Endpoint.defer ~auth:required (Account_api.get_current_user ()) current;
    Endpoint.defer ~auth:required (Account_api.update_current_user ()) update;
  ]

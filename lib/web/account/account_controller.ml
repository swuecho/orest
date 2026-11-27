(* HTTP delivery for accounts: registration, login, and the current user. The
   endpoints keep their historical paths ([POST /api/users], [POST /api/users/login],
   [GET|PUT /api/user]) and operation ids so existing clients keep working; the error
   body is the framework's standard [{ error, details }] format. *)

type authentication = Account.t Authentication.scheme

let public (_ : authentication) = Authentication.public
let required (scheme : authentication) = scheme.required

let validate_login (request : Account_dto.login_request) =
  let open Validation.Syntax in
  let user = request.user in
  let+ email = Validation.parsed ~field:"email" Email.parse user.email
  and+ password = Validation.parsed ~field:"password" Password.parse user.password in
  ({ email; password } : Account_input.credentials)

let validate_registration (request : Account_dto.registration_request) =
  let open Validation.Syntax in
  let user = request.user in
  let+ email = Validation.parsed ~field:"email" Email.parse user.email
  and+ username = Validation.parsed ~field:"username" Username.parse user.username
  and+ password =
    Validation.parsed ~field:"password" New_password.parse user.password
  in
  ({ email; username; password } : Account_input.registration)

let validate_update_fields (update : Account_dto.update_fields_patch) =
  let open Validation.Syntax in
  let unchanged_if_null value = Option.join (Json_field.to_option value) in
  let email = unchanged_if_null update.email in
  let username = unchanged_if_null update.username in
  let password = unchanged_if_null update.password in
  let nullable = function
    | Json_field.Absent -> None
    | Json_field.Null | Json_field.Value "" -> Some None
    | Json_field.Value value -> Some (Some value)
  in
  (* An empty update is rejected before any field is checked; the field checks are
     independent, so their errors accumulate. *)
  Result.bind
    (Validation.require_any ~field:"user"
       [
         Option.is_some email;
         Option.is_some username;
         Option.is_some password;
         update.bio <> Json_field.Absent;
         update.image <> Json_field.Absent;
       ])
    (fun () ->
      let+ email = Validation.optional_parsed ~field:"email" Email.parse email
      and+ username =
        Validation.optional_parsed ~field:"username" Username.parse username
      and+ password =
        Validation.optional_parsed ~field:"password" New_password.parse password
      in
      ({
         email;
         username;
         password;
         bio = nullable update.bio;
         image = nullable update.image;
       }
        : Account_input.update))

let update_fields_codec =
  Account_dto.update_fields_patch_codec
  |> Api_codec.Request.and_then validate_update_fields

let validate_update (request : Account_dto.update_request) =
  Api_codec.Request.validate update_fields_codec request.user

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
    Endpoint.defer ~auth:public
      (Account_api.login_user () |> Spec.validate_body validate_login)
      login;
    Endpoint.defer ~auth:public
      (Account_api.register_user () |> Spec.validate_body validate_registration)
      register;
    Endpoint.defer ~auth:required (Account_api.get_current_user ()) current;
    Endpoint.defer ~auth:required
      (Account_api.update_current_user () |> Spec.validate_body validate_update)
      update;
  ]

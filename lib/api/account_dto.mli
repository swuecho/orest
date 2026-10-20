(** Wire types for the account request bodies. *)

type login_request
type registration_request
type update_request

val login_request_of_yojson : Yojson.Safe.t -> (login_request, string) result

val registration_request_of_yojson :
  Yojson.Safe.t -> (registration_request, string) result

val update_request_of_yojson : Yojson.Safe.t -> (update_request, string) result
val login_request_openapi_schema : Yojson.Safe.t
val registration_request_openapi_schema : Yojson.Safe.t
val update_request_openapi_schema : Yojson.Safe.t
val validate_login : login_request -> Account_input.credentials Validation.t

val validate_registration :
  registration_request -> Account_input.registration Validation.t

val validate_update : update_request -> Account_input.update Validation.t
val login_codec : (login_request, Account_input.credentials) Api_codec.Request.t

val registration_codec :
  (registration_request, Account_input.registration) Api_codec.Request.t

val update_codec : (update_request, Account_input.update) Api_codec.Request.t
val response_openapi_schema : Yojson.Safe.t
val response : Account.t -> string -> Yojson.Safe.t
val response_with_token : Account.t * string -> Yojson.Safe.t

type user = {
  email : string;
  token : string;
  username : string;
  bio : string option;
  image : string option;
}
(** The [User] wire form a client decodes from {!response_codec}. *)

val response_codec : (Account.t * string, user) Api_codec.Response.t

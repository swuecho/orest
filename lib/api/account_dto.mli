(** Wire types for the account request and response bodies.

    The request records are concrete so that a client builds them; the codecs below
    encode them for a client and decode and validate them for the server. *)

type login_user = { email : string; password : string }
type login_request = { user : login_user }
type new_user = { username : string; email : string; password : string }
type registration_request = { user : new_user }

type update_fields_patch = {
  email : string Json_field.t;
  username : string Json_field.t;
  password : string Json_field.t;
  bio : string Json_field.t;
  image : string Json_field.t;
}
(** Every field may be absent (unchanged), [null], or a value. *)

type update_request = { user : update_fields_patch }

val login_request_of_yojson : Yojson.Safe.t -> (login_request, string) result

val registration_request_of_yojson :
  Yojson.Safe.t -> (registration_request, string) result

val update_request_of_yojson : Yojson.Safe.t -> (update_request, string) result
val login_request_openapi_schema : Yojson.Safe.t
val registration_request_openapi_schema : Yojson.Safe.t
val update_request_openapi_schema : Yojson.Safe.t
val login_request_codec : (login_request, login_request) Api_codec.Request.t

val registration_request_codec :
  (registration_request, registration_request) Api_codec.Request.t

val update_request_codec : (update_request, update_request) Api_codec.Request.t

val update_fields_patch_codec :
  (update_fields_patch, update_fields_patch) Api_codec.Request.t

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

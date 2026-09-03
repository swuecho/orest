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
val validate_login : login_request -> Realworld_user_input.credentials Validation.t

val validate_registration :
  registration_request -> Realworld_user_input.registration Validation.t

val validate_update : update_request -> Realworld_user_input.update Validation.t
val login_codec : (login_request, Realworld_user_input.credentials) Api_codec.Request.t

val registration_codec :
  (registration_request, Realworld_user_input.registration) Api_codec.Request.t

val update_codec : (update_request, Realworld_user_input.update) Api_codec.Request.t
val response_openapi_schema : Yojson.Safe.t
val response : Realworld.user -> string -> Yojson.Safe.t
val response_with_token : Realworld.user * string -> Yojson.Safe.t
val response_codec : (Realworld.user * string) Api_codec.Response.t

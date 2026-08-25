type login_request
type registration_request
type update_request

val login_request_of_yojson : Yojson.Safe.t -> (login_request, string) result
val registration_request_of_yojson : Yojson.Safe.t -> (registration_request, string) result
val update_request_of_yojson : Yojson.Safe.t -> (update_request, string) result
val login_request_openapi_schema : Yojson.Safe.t
val registration_request_openapi_schema : Yojson.Safe.t
val update_request_openapi_schema : Yojson.Safe.t
val validate_login :
  login_request -> Realworld_user_validation.credentials Validation.t
val validate_registration :
  registration_request -> Realworld_user_validation.registration Validation.t
val validate_update :
  update_request -> Realworld_user_validation.update Validation.t
val login_body :
  (login_request, Realworld_user_validation.credentials) Endpoint.json_body
val registration_body :
  (registration_request, Realworld_user_validation.registration)
  Endpoint.json_body
val update_body :
  (update_request, Realworld_user_validation.update) Endpoint.json_body
val response_openapi_schema : Yojson.Safe.t
val response : Realworld.user -> string -> Yojson.Safe.t
val response_with_token : Realworld.user * string -> Yojson.Safe.t

type login_user = private { email : string; password : string }
type login_request = private { user : login_user }
type new_user = private { username : string; email : string; password : string }
type registration_request = private { user : new_user }
type nullable_string = private Absent | Present of string option
type update = private
  { email : string option;
    username : string option;
    password : string option;
    bio : nullable_string;
    image : nullable_string }
type update_request = private { user : update }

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
val response_openapi_schema : Yojson.Safe.t
val response : Realworld.user -> string -> Yojson.Safe.t
val response_with_token : Realworld.user * string -> Yojson.Safe.t

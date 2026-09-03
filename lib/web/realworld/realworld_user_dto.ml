type login_user = { email : string; password : string }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "LoginUser"]

type login_request = { user : login_user }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "LoginRequest"]

let validate_login (request : login_request) =
  let open Result.Syntax in
  let user = request.user in
  let+ email = Validation.parsed ~field:"email" Email.parse user.email
  and+ password = Validation.parsed ~field:"password" Password.parse user.password in
  ({ email; password } : Realworld_user_input.credentials)

type new_user = { username : string; email : string; password : string }
[@@deriving of_yojson { strict = true }, openapi_schema] [@@openapi.component "NewUser"]

type registration_request = { user : new_user }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "RegistrationRequest"]

let validate_registration (request : registration_request) =
  let open Result.Syntax in
  let user = request.user in
  let+ email = Validation.parsed ~field:"email" Email.parse user.email
  and+ username = Validation.parsed ~field:"username" Username.parse user.username
  and+ password =
    Validation.parsed ~field:"password" New_password.parse user.password
  in
  ({ email; username; password } : Realworld_user_input.registration)

(* Profile fields have three API states: missing (unchanged), null or empty (cleared),
   and a value. [Json_field] keeps the first two apart where a derived option cannot. *)
type update = {
  email : string option; [@default None]
  username : string option; [@default None]
  password : string option; [@default None]
  bio : Json_field.String.t; [@default Json_field.Absent]
  image : Json_field.String.t; [@default Json_field.Absent]
}
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateUser"]

type update_request = { user : update }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateUserRequest"]

let validate_update (request : update_request) =
  let open Result.Syntax in
  let update = request.user in
  let nullable = function
    | Json_field.Absent -> None
    | Json_field.Null | Json_field.Value "" -> Some None
    | Json_field.Value value -> Some (Some value)
  in
  let* () =
    Validation.require_any ~field:"user"
      [
        Option.is_some update.email;
        Option.is_some update.username;
        Option.is_some update.password;
        update.bio <> Json_field.Absent;
        update.image <> Json_field.Absent;
      ]
  in
  let+ email = Validation.optional_parsed ~field:"email" Email.parse update.email
  and+ username =
    Validation.optional_parsed ~field:"username" Username.parse update.username
  and+ password =
    Validation.optional_parsed ~field:"password" New_password.parse update.password
  in
  ({
     email;
     username;
     password;
     bio = nullable update.bio;
     image = nullable update.image;
   }
    : Realworld_user_input.update)

let login_codec =
  Api_codec.Request.make ~schema:login_request_openapi_schema
    ~decode:login_request_of_yojson ~validate:validate_login

let registration_codec =
  Api_codec.Request.make ~schema:registration_request_openapi_schema
    ~decode:registration_request_of_yojson ~validate:validate_registration

let update_codec =
  Api_codec.Request.make ~schema:update_request_openapi_schema
    ~decode:update_request_of_yojson ~validate:validate_update

type user = {
  email : string;
  token : string;
  username : string;
  bio : string option; [@openapi.required]
  image : string option; [@openapi.required]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "User"]

let user_codec =
  Api_codec.Response.make ~schema:user_openapi_schema
    ~encode:(fun ((user : Realworld.user), token) ->
      user_to_yojson
        {
          email = Email.to_string user.email;
          token;
          username = Username.to_string user.username;
          bio = user.bio;
          image = user.image;
        })

let response_codec =
  Api_codec.Response.wrap ~key:"user" ~component:"UserResponse" user_codec

let response_with_token = Api_codec.Response.encode response_codec
let response user token = response_with_token (user, token)
let response_openapi_schema = Api_codec.Response.schema response_codec

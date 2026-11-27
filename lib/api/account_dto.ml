type login_user = { email : string; password : string }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema]
[@@openapi.component "LoginUser"]

type login_request = { user : login_user }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "LoginRequest"]

type new_user = { username : string; email : string; password : string }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema]
[@@openapi.component "NewUser"]

type registration_request = { user : new_user }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "RegistrationRequest"]

(* Nullable wire fields preserve the existing update contract. The generated patch
   keeps omission and null distinct; validation in the controller decides whether null
   means unchanged (credentials) or cleared (profile fields). *)
type update_fields = {
  email : string option;
  username : string option;
  password : string option;
  bio : string option;
  image : string option;
}
[@@deriving patch] [@@patch.component "UpdateUser"]

type update_request = { user : update_fields_patch }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "UpdateUserRequest"]

type user = {
  email : string;
  token : string;
  username : string;
  bio : string option; [@openapi.required]
  image : string option; [@openapi.required]
}
[@@deriving yojson, openapi_schema, response_codec] [@@openapi.component "User"]

let user_codec =
  Api_codec.Response.contramap
    (fun ((user : Account.t), token) ->
      {
        email = Email.to_string user.email;
        token;
        username = Username.to_string user.username;
        bio = user.bio;
        image = user.image;
      })
    user_response

let response_codec =
  Api_codec.Response.wrap ~key:"user" ~component:"UserResponse" user_codec

let response_with_token = Api_codec.Response.encode response_codec
let response account token = response_with_token (account, token)
let response_openapi_schema = Api_codec.Response.schema response_codec

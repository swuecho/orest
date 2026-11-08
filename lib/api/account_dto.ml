type login_user = { email : string; password : string }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema]
[@@openapi.component "LoginUser"]

type login_request = { user : login_user }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "LoginRequest"]

let validate_login (request : login_request) =
  let open Validation.Syntax in
  let user = request.user in
  let+ email = Validation.parsed ~field:"email" Email.parse user.email
  and+ password = Validation.parsed ~field:"password" Password.parse user.password in
  ({ email; password } : Account_input.credentials)

type new_user = { username : string; email : string; password : string }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema]
[@@openapi.component "NewUser"]

type registration_request = { user : new_user }
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]
[@@openapi.component "RegistrationRequest"]

let validate_registration (request : registration_request) =
  let open Validation.Syntax in
  let user = request.user in
  let+ email = Validation.parsed ~field:"email" Email.parse user.email
  and+ username = Validation.parsed ~field:"username" Username.parse user.username
  and+ password =
    Validation.parsed ~field:"password" New_password.parse user.password
  in
  ({ email; username; password } : Account_input.registration)

(* Nullable wire fields preserve the existing update contract. The generated patch
   keeps omission and null distinct; validation below decides whether null means
   unchanged (credentials) or cleared (profile fields). *)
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

let validate_update_fields (update : update_fields_patch) =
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
  update_fields_patch_codec |> Api_codec.Request.and_then validate_update_fields

let validate_update (request : update_request) =
  Api_codec.Request.validate update_fields_codec request.user

let login_codec = login_request_codec |> Api_codec.Request.and_then validate_login

let registration_codec =
  registration_request_codec |> Api_codec.Request.and_then validate_registration

let update_codec = update_request_codec |> Api_codec.Request.and_then validate_update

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

type login_user = { email : string; password : string }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "LoginUser"]

type login_request = { user : login_user }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "LoginRequest"]

let validate_login (request : login_request) =
  let email = Validation.parsed ~field:"email" Email.parse request.user.email in
  let password =
    Validation.string ~trim:false ~field:"password"
      [ (Validation.nonempty, "can't be blank") ]
      request.user.password
  in
  Validation.map2
    (fun email password -> ({ email; password } : Realworld_user_command.credentials))
    email password

type new_user = { username : string; email : string; password : string }
[@@deriving of_yojson { strict = true }, openapi_schema] [@@openapi.component "NewUser"]

type registration_request = { user : new_user }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "RegistrationRequest"]

let validate_registration (request : registration_request) =
  let email = Validation.parsed ~field:"email" Email.parse request.user.email in
  let username =
    Validation.parsed ~field:"username" Username.parse request.user.username
  in
  let password =
    Validation.string ~trim:false ~field:"password"
      [
        (Validation.nonempty, "can't be blank");
        (Validation.minimum_length 8, "is too short (minimum is 8 characters)");
      ]
      request.user.password
  in
  Validation.map3
    (fun email username password ->
      ({ email; username; password } : Realworld_user_command.registration))
    email username password

type nullable_string = Absent | Present of string option

let nullable_string_of_yojson = function
  | `Null -> Ok (Present None)
  | `String "" -> Ok (Present None)
  | `String value -> Ok (Present (Some value))
  | _ -> Error "expected a string or null"

let nullable_string_openapi_schema =
  Openapi_schema_runtime.nullable (`Assoc [ ("type", `String "string") ])

type update = {
  email : string option; [@default None]
  username : string option; [@default None]
  password : string option; [@default None]
  bio : nullable_string; [@default Absent]
  image : nullable_string; [@default Absent]
}
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateUser"]

type update_request = { user : update }
[@@deriving of_yojson { strict = true }, openapi_schema]
[@@openapi.component "UpdateUserRequest"]

let validate_update (request : update_request) =
  let update = request.user in
  let nullable = function Absent -> None | Present value -> Some value in
  if
    Option.is_none update.email
    && Option.is_none update.username
    && Option.is_none update.password
    && update.bio = Absent && update.image = Absent
  then Validation.invalid "user" "must contain at least one field"
  else
    let email =
      Validation.optional (Validation.parsed ~field:"email" Email.parse) update.email
    in
    let username =
      Validation.optional
        (Validation.parsed ~field:"username" Username.parse)
        update.username
    in
    let password =
      Validation.optional
        (Validation.string ~trim:false ~field:"password"
           [
             (Validation.nonempty, "can't be blank");
             (Validation.minimum_length 8, "is too short (minimum is 8 characters)");
           ])
        update.password
    in
    Validation.map3
      (fun email username password ->
        ({
           email;
           username;
           password;
           bio = nullable update.bio;
           image = nullable update.image;
         }
          : Realworld_user_command.update))
      email username password

type user = {
  email : string;
  token : string;
  username : string;
  bio : string option; [@openapi.required]
  image : string option; [@openapi.required]
}
[@@deriving to_yojson, openapi_schema] [@@openapi.component "User"]

type response = { user : user }
[@@deriving to_yojson, openapi_schema] [@@openapi.component "UserResponse"]

let response (user : Realworld.user) token =
  response_to_yojson
    {
      user =
        {
          email = Email.to_string user.email;
          token;
          username = Username.to_string user.username;
          bio = user.bio;
          image = user.image;
        };
    }

let response_with_token (user, token) = response user token

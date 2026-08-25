type login_user = { email : string; password : string }
[@@deriving of_yojson, openapi_schema]
[@@openapi.component "LoginUser"]

type login_request = { user : login_user }
[@@deriving of_yojson, openapi_schema]
[@@openapi.component "LoginRequest"]

let validate_login (request : login_request) =
  Realworld_user_validation.credentials ~email:request.user.email
    ~password:request.user.password

type new_user = { username : string; email : string; password : string }
[@@deriving of_yojson, openapi_schema]
[@@openapi.component "NewUser"]

type registration_request = { user : new_user }
[@@deriving of_yojson, openapi_schema]
[@@openapi.component "RegistrationRequest"]

let validate_registration (request : registration_request) =
  Realworld_user_validation.registration ~email:request.user.email
    ~username:request.user.username ~password:request.user.password

type nullable_string = Absent | Present of string option

let nullable_string_of_yojson = function
  | `Null -> Ok (Present None)
  | `String "" -> Ok (Present None)
  | `String value -> Ok (Present (Some value))
  | _ -> Error "expected a string or null"

let nullable_string_openapi_schema =
  Openapi_schema_runtime.nullable (`Assoc [ ("type", `String "string") ])

type update =
  { email : string option [@default None];
    username : string option [@default None];
    password : string option [@default None];
    bio : nullable_string [@default Absent];
    image : nullable_string [@default Absent] }
[@@deriving of_yojson, openapi_schema]
[@@openapi.component "UpdateUser"]

type update_request = { user : update }
[@@deriving of_yojson, openapi_schema]
[@@openapi.component "UpdateUserRequest"]

let validate_update (request : update_request) =
  let update = request.user in
  let nullable = function
    | Absent -> None
    | Present value -> Some value
  in
  Realworld_user_validation.update ~email:update.email
    ~username:update.username ~password:update.password
    ~bio:(nullable update.bio) ~image:(nullable update.image)

let login_body =
  Endpoint.validated_json_body ~schema:login_request_openapi_schema
    ~validate:validate_login login_request_of_yojson

let registration_body =
  Endpoint.validated_json_body ~schema:registration_request_openapi_schema
    ~validate:validate_registration registration_request_of_yojson

let update_body =
  Endpoint.validated_json_body ~schema:update_request_openapi_schema
    ~validate:validate_update update_request_of_yojson

type user =
  { email : string;
    token : string;
    username : string;
    bio : string option [@openapi.required];
    image : string option [@openapi.required] }
[@@deriving to_yojson, openapi_schema]
[@@openapi.component "User"]

type response = { user : user }
[@@deriving to_yojson, openapi_schema]
[@@openapi.component "UserResponse"]

let response (user : Realworld.user) token =
  response_to_yojson
    { user =
        { email = Email.to_string user.email;
          token;
          username = Username.to_string user.username;
          bio = user.bio;
          image = user.image } }

let response_with_token (user, token) = response user token

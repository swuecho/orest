type authenticate = Realworld.user Authentication.authenticate
type authenticated = Realworld.user Authentication.authenticated

let token_scheme = "Token"

let slug =
  Route.param ~name:"slug"
    (Parameter.Codec.make ~schema:Endpoint.string_schema Slug.parse)

let username =
  Route.param ~name:"username"
    (Parameter.Codec.make ~schema:Endpoint.string_schema Username.parse)

let public = Authentication.public
let optional authenticate = Authentication.optional ~scheme:token_scheme authenticate
let required authenticate = Authentication.required ~scheme:token_scheme authenticate
let user = Authentication.principal
let user_id authenticated = (user authenticated : Realworld.user).id
let encoded_token = Authentication.encoded_token
let optional_user_id authenticated = Option.map user_id authenticated

let error_response ~status ~description =
  Endpoint.response ~status ~description
    ~schema:Realworld_error_dto.response_openapi_schema ()

let standard_error_responses =
  [
    error_response ~status:"401" ~description:"Authentication failed";
    error_response ~status:"403" ~description:"Operation is forbidden";
    error_response ~status:"404" ~description:"Resource was not found";
    error_response ~status:"409" ~description:"Resource already exists";
    error_response ~status:"422" ~description:"Request validation failed";
    error_response ~status:"500" ~description:"Internal server error";
    error_response ~status:"503" ~description:"Infrastructure is unavailable";
  ]

let request_error_responses =
  [
    error_response ~status:"413" ~description:"Request body is too large";
    error_response ~status:"415" ~description:"Content type is not application/json";
  ]

let policy =
  Endpoint.policy ~error_responses:standard_error_responses ~request_error_responses
    ~respond_error:Realworld_http.respond_error
    ~respond_request_error:Realworld_http.respond_request_error ()

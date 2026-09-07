type authenticate = Realworld.user Authentication.authenticate
type authenticated = Realworld.user Authentication.authenticated
type authentication = Realworld.user Authentication.scheme

let token_scheme = "Token"
let slug = Route.param ~name:"slug" Parameter.Codec.(refine Slug.parse string)

let username =
  Route.param ~name:"username" Parameter.Codec.(refine Username.parse string)

let public = Authentication.public

let authentication authenticate =
  Authentication.scheme ~scheme:token_scheme
    ~description:"Use the complete value: Token <jwt>" authenticate

let user = Authentication.principal
let user_id authenticated = (user authenticated : Realworld.user).id
let encoded_token = Authentication.encoded_token
let optional_user_id authenticated = Option.map user_id authenticated

(* The catalogue of statuses comes from the framework's status policy; RealWorld only
   chooses the error body schema and its 422 for malformed JSON. *)
let policy =
  Endpoint.json_policy ~schema:Realworld_error_dto.response_openapi_schema
    ~request_error_status:Realworld_http.request_error_status
    ~error_body:Realworld_http.error_body
    ~request_error_body:Realworld_http.request_error_body ()

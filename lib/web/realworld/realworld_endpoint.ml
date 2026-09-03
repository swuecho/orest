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

(* The catalogue of statuses comes from the framework's status policy; RealWorld only
   chooses the error body schema and its 422 for malformed JSON. *)
let policy =
  let schema = Realworld_error_dto.response_openapi_schema in
  Endpoint.policy
    ~error_responses:(Endpoint.error_responses ~schema ())
    ~request_error_responses:
      (Endpoint.request_error_responses ~schema
         ~status:Realworld_http.request_error_status ())
    ~respond_error:Realworld_http.respond_error
    ~respond_request_error:Realworld_http.respond_request_error ()

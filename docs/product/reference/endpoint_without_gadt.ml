(* Historical reference only: the last Endpoint implementation before the GADT
   conversion in commit 98f03c9. This file is intentionally outside the Dune library.
   Do not edit it to follow the active API; see docs/endpoint-gadt-comparison.md. *)

type http_method = Api_contract.http_method
type parameter_location = Api_contract.parameter_location
type parameter = Api_contract.parameter
type response = Api_contract.response
type security = Api_contract.security = No_security | Required_token | Optional_token

type ('raw, 'validated) json_body = {
  decode : Yojson.Safe.t -> ('raw, string) result;
  validate : 'raw -> 'validated Validation.t;
  body_schema : Yojson.Safe.t;
}

type 'a json_response = {
  encode : 'a -> Yojson.Safe.t;
  response_schema : Yojson.Safe.t;
  response_status : Dream.status;
  response_description : string;
}

type t = { contract : Api_contract.operation; handler : Dream.handler }

let string_schema = `Assoc [ ("type", `String "string") ]
let integer_schema = `Assoc [ ("type", `String "integer") ]

let parameter ?description ?(required = false) ~location ~name schema =
  ({ name; location; required; description; schema } : parameter)

let response ?schema ~status ~description () =
  ({ status; description; schema } : response)

let standard_error_responses =
  [
    response ~status:"401" ~description:"Authentication failed"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"403" ~description:"Operation is forbidden"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"404" ~description:"Resource was not found"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"409" ~description:"Resource already exists"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"422" ~description:"Request validation failed"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"500" ~description:"Internal server error"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"503" ~description:"Infrastructure is unavailable"
      ~schema:Realworld_error_dto.response_openapi_schema ();
  ]

let json_request_error_responses =
  [
    response ~status:"413" ~description:"Request body is too large"
      ~schema:Realworld_error_dto.response_openapi_schema ();
    response ~status:"415" ~description:"Content type is not application/json"
      ~schema:Realworld_error_dto.response_openapi_schema ();
  ]

let json_body ~schema decode =
  { decode; validate = Validation.valid; body_schema = schema }

let validated_json_body ~schema ~validate decode =
  { decode; validate; body_schema = schema }

let json_response ?(status = `OK) ~description ~schema encode =
  {
    encode;
    response_schema = schema;
    response_status = status;
    response_description = description;
  }

let documented_json_response json =
  response
    ~status:(string_of_int (Dream.status_to_int json.response_status))
    ~description:json.response_description ~schema:json.response_schema ()

let make ?(tags = []) ?(parameters = []) ?request_schema
    ?(responses = [ response ~status:"200" ~description:"Successful response" () ])
    ?(security = No_security) ~meth ~operation_id ~summary path handler =
  let contract : Api_contract.operation =
    {
      meth;
      path;
      tags;
      summary;
      operation_id;
      parameters;
      request_schema;
      responses;
      security;
    }
  in
  { contract; handler }

let get = make ~meth:`GET
let post = make ~meth:`POST
let put = make ~meth:`PUT
let patch = make ~meth:`PATCH
let delete = make ~meth:`DELETE

let post_with_body ?tags ?parameters ?security ~summary ~operation_id ~body ~responses
    path handler =
  post ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema
    ~responses:(responses @ json_request_error_responses)
    path handler

let put_with_body ?tags ?parameters ?security ~summary ~operation_id ~body ~responses
    path handler =
  put ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema
    ~responses:(responses @ json_request_error_responses)
    path handler

let respond_json ?(respond_error = Error_policy.respond_error) response request
    operation =
  let open Lwt.Syntax in
  let* result = operation request in
  match result with
  | Ok value -> Http.json ~status:response.response_status (response.encode value)
  | Error error -> respond_error request error

let get_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error ~summary
    ~operation_id ~response path operation =
  let handler request = respond_json ?respond_error response request operation in
  get ?tags ?parameters ?security ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let respond_json_with_auth ?(respond_error = Error_policy.respond_error) auth response
    request operation =
  let open Lwt.Syntax in
  let* context = Authentication.resolve auth request in
  match context with
  | Error error -> respond_error request error
  | Ok context -> respond_json ~respond_error response request (operation context)

let get_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error ~auth
    ~summary ~operation_id ~response path operation =
  let handler request =
    respond_json_with_auth ?respond_error auth response request operation
  in
  get ?tags ?parameters
    ~security:(Authentication.security auth)
    ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let post_result_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id ~response path operation =
  let handler request = respond_json ?respond_error response request operation in
  post ?tags ?parameters ?security ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let post_result_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ~auth ~summary ~operation_id ~response path operation =
  let handler request =
    respond_json_with_auth ?respond_error auth response request operation
  in
  post ?tags ?parameters
    ~security:(Authentication.security auth)
    ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let delete_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id ~response path operation =
  let handler request = respond_json ?respond_error response request operation in
  delete ?tags ?parameters ?security ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let delete_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error ~auth
    ~summary ~operation_id ~response path operation =
  let handler request =
    respond_json_with_auth ?respond_error auth response request operation
  in
  delete ?tags ?parameters
    ~security:(Authentication.security auth)
    ~summary ~operation_id
    ~responses:(documented_json_response response :: error_responses)
    path handler

let with_json_body ?(respond_error = Error_policy.respond_error)
    ?(respond_request_error = Error_policy.respond_request_error) body response
    operation request =
  let open Lwt.Syntax in
  let* decoded = Request_body.decode_body body.decode request in
  match decoded with
  | Error error -> respond_request_error request error
  | Ok raw -> (
      match body.validate raw with
      | Error errors -> respond_error request (App_error.Invalid_input errors)
      | Ok validated ->
          respond_json ~respond_error response request (operation validated))

let with_json_body_and_auth ?(respond_error = Error_policy.respond_error)
    ?(respond_request_error = Error_policy.respond_request_error) auth body response
    operation request =
  let open Lwt.Syntax in
  let* context = Authentication.resolve auth request in
  match context with
  | Error error -> respond_error request error
  | Ok context -> (
      let* decoded = Request_body.decode_body body.decode request in
      match decoded with
      | Error error -> respond_request_error request error
      | Ok raw -> (
          match body.validate raw with
          | Error errors -> respond_error request (App_error.Invalid_input errors)
          | Ok validated ->
              respond_json ~respond_error response request (operation context validated)
          ))

let post_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ?respond_request_error ~summary ~operation_id ~body ~response path operation =
  let handler request =
    with_json_body ?respond_error ?respond_request_error body response operation request
  in
  post ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema
    ~responses:
      ((documented_json_response response :: error_responses)
      @ json_request_error_responses)
    path handler

let post_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ?respond_request_error ~auth ~summary ~operation_id ~body ~response path operation =
  let handler request =
    with_json_body_and_auth ?respond_error ?respond_request_error auth body response
      operation request
  in
  post ?tags ?parameters
    ~security:(Authentication.security auth)
    ~summary ~operation_id ~request_schema:body.body_schema
    ~responses:
      ((documented_json_response response :: error_responses)
      @ json_request_error_responses)
    path handler

let put_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ?respond_request_error ~summary ~operation_id ~body ~response path operation =
  let handler request =
    with_json_body ?respond_error ?respond_request_error body response operation request
  in
  put ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema
    ~responses:
      ((documented_json_response response :: error_responses)
      @ json_request_error_responses)
    path handler

let put_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ?respond_request_error ~auth ~summary ~operation_id ~body ~response path operation =
  let handler request =
    with_json_body_and_auth ?respond_error ?respond_request_error auth body response
      operation request
  in
  put ?tags ?parameters
    ~security:(Authentication.security auth)
    ~summary ~operation_id ~request_schema:body.body_schema
    ~responses:
      ((documented_json_response response :: error_responses)
      @ json_request_error_responses)
    path handler

let patch_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ?respond_request_error ~summary ~operation_id ~body ~response path operation =
  let handler request =
    with_json_body ?respond_error ?respond_request_error body response operation request
  in
  patch ?tags ?parameters ?security ~summary ~operation_id
    ~request_schema:body.body_schema
    ~responses:
      ((documented_json_response response :: error_responses)
      @ json_request_error_responses)
    path handler

let no_content_handler ?(respond_error = Error_policy.respond_error) operation request =
  let open Lwt.Syntax in
  let* result = operation request in
  match result with
  | Ok () -> Dream.empty `No_Content
  | Error error -> respond_error request error

let no_content_handler_with_auth ?(respond_error = Error_policy.respond_error) auth
    operation request =
  let open Lwt.Syntax in
  let* context = Authentication.resolve auth request in
  match context with
  | Error error -> respond_error request error
  | Ok context -> no_content_handler ~respond_error (operation context) request

let delete_no_content ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id path operation =
  delete ?tags ?parameters ?security ~summary ~operation_id
    ~responses:(response ~status:"204" ~description:"No content" () :: error_responses)
    path
    (no_content_handler ?respond_error operation)

let delete_no_content_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ~auth ~summary ~operation_id path operation =
  delete ?tags ?parameters
    ~security:(Authentication.security auth)
    ~summary ~operation_id
    ~responses:(response ~status:"204" ~description:"No content" () :: error_responses)
    path
    (no_content_handler_with_auth ?respond_error auth operation)

let dream_route endpoint =
  match endpoint.contract.meth with
  | `GET -> Dream.get endpoint.contract.path endpoint.handler
  | `POST -> Dream.post endpoint.contract.path endpoint.handler
  | `PUT -> Dream.put endpoint.contract.path endpoint.handler
  | `PATCH -> Dream.patch endpoint.contract.path endpoint.handler
  | `DELETE -> Dream.delete endpoint.contract.path endpoint.handler

let dream_routes endpoints = List.map dream_route endpoints
let contract endpoint = endpoint.contract
let contracts endpoints = List.map contract endpoints

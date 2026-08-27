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

type no_body
(** Type witnesses used by the endpoint compiler. The parameters preserve the request
    value, authentication context, and successful response type until the final Dream
    route is assembled. *)

type has_body
type json_output
type empty_output

type _ endpoint_method =
  | Get_method : no_body endpoint_method
  | Post_method : 'body endpoint_method
  | Put_method : 'body endpoint_method
  | Patch_method : has_body endpoint_method
  | Delete_method : no_body endpoint_method

type _ authentication =
  | Unchecked : security -> unit authentication
  | Authenticated : 'context Realworld_auth.policy -> 'context authentication

type (_, _, _, _) operation =
  | Without_body :
      ('context -> Dream.request -> ('output, App_error.t) result Lwt.t)
      -> (no_body, 'context, 'output, json_output) operation
  | With_body :
      ('raw, 'input) json_body
      * ('context -> 'input -> Dream.request -> ('output, App_error.t) result Lwt.t)
      -> (has_body, 'context, 'output, json_output) operation
  | Without_body_no_content :
      ('context -> Dream.request -> (unit, App_error.t) result Lwt.t)
      -> (no_body, 'context, unit, empty_output) operation

type (_, _) representation =
  | Json_output : 'output json_response -> ('output, json_output) representation
  | Empty_output : (unit, empty_output) representation

type ('body, 'context, 'output, 'representation) specification = {
  meth : 'body endpoint_method;
  authentication : 'context authentication;
  operation : ('body, 'context, 'output, 'representation) operation;
  representation : ('output, 'representation) representation;
}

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

let resolve_authentication : type context.
    context authentication -> Dream.request -> (context, App_error.t) result Lwt.t =
 fun authentication request ->
  match authentication with
  | Unchecked _ -> Lwt_result.return ()
  | Authenticated policy -> Realworld_auth.resolve policy request

let authentication_security : type context. context authentication -> security =
  function
  | Unchecked security -> security
  | Authenticated policy -> Realworld_auth.security policy

let method_value : type body. body endpoint_method -> http_method = function
  | Get_method -> `GET
  | Post_method -> `POST
  | Put_method -> `PUT
  | Patch_method -> `PATCH
  | Delete_method -> `DELETE

let compile ?tags ?parameters ?(error_responses = [])
    ?(respond_error = Http.respond_error)
    ?(respond_request_error = Http.respond_request_error) ~summary ~operation_id path
    specification =
  let compile_specification : type body context output representation.
      (body, context, output, representation) specification -> t =
   fun specification ->
    let security = authentication_security specification.authentication in
    let execute_json response operation request =
      let open Lwt.Syntax in
      let* result = operation request in
      match result with
      | Ok value -> Http.json ~status:response.response_status (response.encode value)
      | Error error -> respond_error request error
    in
    let execute_no_content operation request =
      let open Lwt.Syntax in
      let* result = operation request in
      match result with
      | Ok () -> Dream.empty `No_Content
      | Error error -> respond_error request error
    in
    let handler, request_schema, success_response, request_errors =
      match (specification.operation, specification.representation) with
      | Without_body operation, Json_output response ->
          ( (fun request ->
              let open Lwt.Syntax in
              let* context =
                resolve_authentication specification.authentication request
              in
              match context with
              | Error error -> respond_error request error
              | Ok context -> execute_json response (operation context) request),
            None,
            documented_json_response response,
            [] )
      | With_body (body, operation), Json_output response ->
          ( (fun request ->
              let open Lwt.Syntax in
              let* context =
                resolve_authentication specification.authentication request
              in
              match context with
              | Error error -> respond_error request error
              | Ok context -> (
                  let* decoded = Http.decode_body body.decode request in
                  match decoded with
                  | Error error -> respond_request_error request error
                  | Ok raw -> (
                      match body.validate raw with
                      | Error errors ->
                          respond_error request (App_error.Invalid_input errors)
                      | Ok input ->
                          execute_json response (operation context input) request))),
            Some body.body_schema,
            documented_json_response response,
            json_request_error_responses )
      | Without_body_no_content operation, Empty_output ->
          ( (fun request ->
              let open Lwt.Syntax in
              let* context =
                resolve_authentication specification.authentication request
              in
              match context with
              | Error error -> respond_error request error
              | Ok context -> execute_no_content (operation context) request),
            None,
            response ~status:"204" ~description:"No content" (),
            [] )
    in
    make ?tags ?parameters ~security
      ~meth:(method_value specification.meth)
      ~summary ~operation_id ?request_schema
      ~responses:((success_response :: error_responses) @ request_errors)
      path handler
  in
  compile_specification specification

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

let respond_json ?(respond_error = Http.respond_error) response request operation =
  let open Lwt.Syntax in
  let* result = operation request in
  match result with
  | Ok value -> Http.json ~status:response.response_status (response.encode value)
  | Error error -> respond_error request error

let get_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error ~summary
    ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Get_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body (fun () -> operation);
      representation = Json_output response;
    }

let respond_json_with_auth ?(respond_error = Http.respond_error) auth response request
    operation =
  let open Lwt.Syntax in
  let* context = Realworld_auth.resolve auth request in
  match context with
  | Error error -> respond_error request error
  | Ok context -> respond_json ~respond_error response request (operation context)

let get_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error ~auth
    ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Get_method;
      authentication = Authenticated auth;
      operation = Without_body operation;
      representation = Json_output response;
    }

let post_result_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body (fun () -> operation);
      representation = Json_output response;
    }

let post_result_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ~auth ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Authenticated auth;
      operation = Without_body operation;
      representation = Json_output response;
    }

let delete_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body (fun () -> operation);
      representation = Json_output response;
    }

let delete_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error ~auth
    ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Authenticated auth;
      operation = Without_body operation;
      representation = Json_output response;
    }

let with_json_body ?(respond_error = Http.respond_error)
    ?(respond_request_error = Http.respond_request_error) body response operation
    request =
  let open Lwt.Syntax in
  let* decoded = Http.decode_body body.decode request in
  match decoded with
  | Error error -> respond_request_error request error
  | Ok raw -> (
      match body.validate raw with
      | Error errors -> respond_error request (App_error.Invalid_input errors)
      | Ok validated ->
          respond_json ~respond_error response request (operation validated))

let with_json_body_and_auth ?(respond_error = Http.respond_error)
    ?(respond_request_error = Http.respond_request_error) auth body response operation
    request =
  let open Lwt.Syntax in
  let* context = Realworld_auth.resolve auth request in
  match context with
  | Error error -> respond_error request error
  | Ok context -> (
      let* decoded = Http.decode_body body.decode request in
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
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = With_body (body, fun () -> operation);
      representation = Json_output response;
    }

let post_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ?respond_request_error ~auth ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Authenticated auth;
      operation = With_body (body, operation);
      representation = Json_output response;
    }

let put_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ?respond_request_error ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Put_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = With_body (body, fun () -> operation);
      representation = Json_output response;
    }

let put_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ?respond_request_error ~auth ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Put_method;
      authentication = Authenticated auth;
      operation = With_body (body, operation);
      representation = Json_output response;
    }

let patch_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ?respond_request_error ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Patch_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = With_body (body, fun () -> operation);
      representation = Json_output response;
    }

let no_content_handler ?(respond_error = Http.respond_error) operation request =
  let open Lwt.Syntax in
  let* result = operation request in
  match result with
  | Ok () -> Dream.empty `No_Content
  | Error error -> respond_error request error

let no_content_handler_with_auth ?(respond_error = Http.respond_error) auth operation
    request =
  let open Lwt.Syntax in
  let* context = Realworld_auth.resolve auth request in
  match context with
  | Error error -> respond_error request error
  | Ok context -> no_content_handler ~respond_error (operation context) request

let delete_no_content ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body_no_content (fun () -> operation);
      representation = Empty_output;
    }

let delete_no_content_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ~auth ~summary ~operation_id path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Authenticated auth;
      operation = Without_body_no_content operation;
      representation = Empty_output;
    }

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

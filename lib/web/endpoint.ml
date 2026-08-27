type http_method = Api_contract.http_method
type parameter_location = Api_contract.parameter_location
type parameter = Api_contract.parameter
type response = Api_contract.response
type security = Api_contract.security = No_security | Required_token | Optional_token
type 'a result_lwt = ('a, App_error.t) result Lwt.t
type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type 'error operation_error_responder =
  Dream.request -> 'error -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t
type 'output handler = Dream.request -> 'output result_lwt

type ('request, 'output) request_handler =
  'request -> Dream.request -> 'output result_lwt

type ('context, 'output) authenticated_handler =
  'context -> Dream.request -> 'output result_lwt

type ('context, 'request, 'output) authenticated_request_handler =
  'context -> 'request -> Dream.request -> 'output result_lwt

type ('input, 'output) body_handler = 'input -> Dream.request -> 'output result_lwt

type ('request, 'input, 'output) request_body_handler =
  'request -> 'input -> Dream.request -> 'output result_lwt

type ('context, 'input, 'output) authenticated_body_handler =
  'context -> 'input -> Dream.request -> 'output result_lwt

type ('context, 'request, 'input, 'output) authenticated_request_body_handler =
  'context -> 'request -> 'input -> Dream.request -> 'output result_lwt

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

module Internal = struct
  type no_body = [ `No_body ]
  (** Type witnesses used by the endpoint compiler. The parameters preserve the request
      value, authentication context, and successful response type until the final Dream
      route is assembled. *)

  type has_body = [ `Has_body ]
  type json_output = [ `Json_output ]
  type empty_output = [ `Empty_output ]

  type _ endpoint_method =
    | Get_method : no_body endpoint_method
    | Post_method : 'body endpoint_method
    | Put_method : 'body endpoint_method
    | Patch_method : has_body endpoint_method
    | Delete_method : no_body endpoint_method

  type _ authentication =
    | Unchecked : security -> unit authentication
    | Authenticated : 'context Realworld_auth.policy -> 'context authentication

  type (_, _, _, _, _) operation =
    | Without_body :
        'request Request_decoder.t
        * ('context -> 'request -> Dream.request -> ('output, 'error) result Lwt.t)
        -> (no_body, 'context, 'output, json_output, 'error) operation
    | With_body :
        'request Request_decoder.t
        * ('raw, 'input) json_body
        * ('context ->
          'request ->
          'input ->
          Dream.request ->
          ('output, 'error) result Lwt.t)
        -> (has_body, 'context, 'output, json_output, 'error) operation
    | Without_body_no_content :
        'request Request_decoder.t
        * ('context -> 'request -> Dream.request -> (unit, 'error) result Lwt.t)
        -> (no_body, 'context, unit, empty_output, 'error) operation

  type (_, _) representation =
    | Json_output : 'output json_response -> ('output, json_output) representation
    | Empty_output : (unit, empty_output) representation

  type ('body, 'context, 'output, 'representation, 'error) specification = {
    meth : 'body endpoint_method;
    authentication : 'context authentication;
    operation : ('body, 'context, 'output, 'representation, 'error) operation;
    representation : ('output, 'representation) representation;
  }
end

open Internal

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

let compile_generic ?tags ?parameters ?(error_responses = [])
    ?(respond_error = Http.respond_error) ~respond_operation_error
    ?(respond_request_error = Http.respond_request_error) ~summary ~operation_id path
    specification =
  let compile_specification : type body context output representation operation_error.
      respond_operation_error:operation_error operation_error_responder ->
      (body, context, output, representation, operation_error) specification -> t =
   fun ~respond_operation_error specification ->
    let security = authentication_security specification.authentication in
    let execute_json response operation request =
      let open Lwt.Syntax in
      let* result = operation request in
      match result with
      | Ok value -> Http.json ~status:response.response_status (response.encode value)
      | Error error -> respond_operation_error request error
    in
    let execute_no_content operation request =
      let open Lwt.Syntax in
      let* result = operation request in
      match result with
      | Ok () -> Dream.empty `No_Content
      | Error error -> respond_operation_error request error
    in
    let handler, decoder_parameters, request_schema, success_response, request_errors =
      match (specification.operation, specification.representation) with
      | Without_body (decoder, operation), Json_output response ->
          ( (fun request ->
              let open Lwt.Syntax in
              let* context =
                resolve_authentication specification.authentication request
              in
              match context with
              | Error error -> respond_error request error
              | Ok context -> (
                  let* decoded = Request_decoder.decode decoder request in
                  match decoded with
                  | Error error -> respond_error request error
                  | Ok decoded ->
                      execute_json response (operation context decoded) request)),
            Request_decoder.parameters decoder,
            None,
            documented_json_response response,
            [] )
      | With_body (decoder, body, operation), Json_output response ->
          ( (fun request ->
              let open Lwt.Syntax in
              let* context =
                resolve_authentication specification.authentication request
              in
              match context with
              | Error error -> respond_error request error
              | Ok context -> (
                  let* decoded_request = Request_decoder.decode decoder request in
                  match decoded_request with
                  | Error error -> respond_error request error
                  | Ok decoded_request -> (
                      let* decoded_body = Http.decode_body body.decode request in
                      match decoded_body with
                      | Error error -> respond_request_error request error
                      | Ok raw -> (
                          match body.validate raw with
                          | Error errors ->
                              respond_error request (App_error.Invalid_input errors)
                          | Ok input ->
                              execute_json response
                                (operation context decoded_request input)
                                request)))),
            Request_decoder.parameters decoder,
            Some body.body_schema,
            documented_json_response response,
            json_request_error_responses )
      | Without_body_no_content (decoder, operation), Empty_output ->
          ( (fun request ->
              let open Lwt.Syntax in
              let* context =
                resolve_authentication specification.authentication request
              in
              match context with
              | Error error -> respond_error request error
              | Ok context -> (
                  let* decoded = Request_decoder.decode decoder request in
                  match decoded with
                  | Error error -> respond_error request error
                  | Ok decoded -> execute_no_content (operation context decoded) request
                  )),
            Request_decoder.parameters decoder,
            None,
            response ~status:"204" ~description:"No content" (),
            [] )
    in
    let parameters = Option.value parameters ~default:[] @ decoder_parameters in
    make ?tags ~parameters ~security
      ~meth:(method_value specification.meth)
      ~summary ~operation_id ?request_schema
      ~responses:((success_response :: error_responses) @ request_errors)
      path handler
  in
  compile_specification ~respond_operation_error specification

let compile ?tags ?parameters ?error_responses ?respond_error ?respond_request_error
    ~summary ~operation_id path specification =
  let operation_responder = Option.value respond_error ~default:Http.respond_error in
  compile_generic ?tags ?parameters ?error_responses ?respond_error
    ?respond_request_error ~respond_operation_error:operation_responder ~summary
    ~operation_id path specification

let unit_request = Request_decoder.succeed ()

let get_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error ~summary
    ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Get_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body (unit_request, fun () () -> operation);
      representation = Json_output response;
    }

let get_json_with_request ?tags ?parameters ?security ?(error_responses = [])
    ?respond_error ~request ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Get_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body (request, fun () -> operation);
      representation = Json_output response;
    }

let get_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error ~auth
    ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Get_method;
      authentication = Authenticated auth;
      operation = Without_body (unit_request, fun context () -> operation context);
      representation = Json_output response;
    }

let get_json_with_auth_request ?tags ?parameters ?(error_responses = []) ?respond_error
    ~auth ~request ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Get_method;
      authentication = Authenticated auth;
      operation = Without_body (request, operation);
      representation = Json_output response;
    }

let post_result_json_with_auth_request ?tags ?parameters ?(error_responses = [])
    ?respond_error ~auth ~request ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Authenticated auth;
      operation = Without_body (request, operation);
      representation = Json_output response;
    }

let delete_json_with_auth_request ?tags ?parameters ?(error_responses = [])
    ?respond_error ~auth ~request ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Authenticated auth;
      operation = Without_body (request, operation);
      representation = Json_output response;
    }

let post_result_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body (unit_request, fun () () -> operation);
      representation = Json_output response;
    }

let post_result_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ~auth ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Authenticated auth;
      operation = Without_body (unit_request, fun context () -> operation context);
      representation = Json_output response;
    }

let delete_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error ~auth
    ~summary ~operation_id ~response path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Authenticated auth;
      operation = Without_body (unit_request, fun context () -> operation context);
      representation = Json_output response;
    }

let post_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ?respond_request_error ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = With_body (unit_request, body, fun () () -> operation);
      representation = Json_output response;
    }

let post_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ?respond_request_error ~auth ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Authenticated auth;
      operation = With_body (unit_request, body, fun context () -> operation context);
      representation = Json_output response;
    }

let post_json_with_auth_request ?tags ?parameters ?error_responses ?respond_error
    ?respond_request_error ~auth ~request ~summary ~operation_id ~body ~response path
    operation =
  compile ?tags ?parameters ?error_responses ?respond_error ?respond_request_error
    ~summary ~operation_id path
    {
      meth = Post_method;
      authentication = Authenticated auth;
      operation = With_body (request, body, operation);
      representation = Json_output response;
    }

let put_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ?respond_request_error ~auth ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Put_method;
      authentication = Authenticated auth;
      operation = With_body (unit_request, body, fun context () -> operation context);
      representation = Json_output response;
    }

let put_json_with_auth_request ?tags ?parameters ?error_responses ?respond_error
    ?respond_request_error ~auth ~request ~summary ~operation_id ~body ~response path
    operation =
  compile ?tags ?parameters ?error_responses ?respond_error ?respond_request_error
    ~summary ~operation_id path
    {
      meth = Put_method;
      authentication = Authenticated auth;
      operation = With_body (request, body, operation);
      representation = Json_output response;
    }

let patch_json ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ?respond_request_error ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Patch_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = With_body (unit_request, body, fun () () -> operation);
      representation = Json_output response;
    }

let patch_json_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ?respond_request_error ~auth ~summary ~operation_id ~body ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Patch_method;
      authentication = Authenticated auth;
      operation = With_body (unit_request, body, fun context () -> operation context);
      representation = Json_output response;
    }

let patch_json_with_request ?tags ?parameters ?security ?(error_responses = [])
    ?respond_error ?respond_request_error ~request ~summary ~operation_id ~body
    ~response path operation =
  compile ?tags ?parameters ?respond_error ?respond_request_error ~error_responses
    ~summary ~operation_id path
    {
      meth = Patch_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = With_body (request, body, fun () -> operation);
      representation = Json_output response;
    }

let patch_json_with_auth_request ?tags ?parameters ?error_responses ?respond_error
    ?respond_request_error ~auth ~request ~summary ~operation_id ~body ~response path
    operation =
  compile ?tags ?parameters ?error_responses ?respond_error ?respond_request_error
    ~summary ~operation_id path
    {
      meth = Patch_method;
      authentication = Authenticated auth;
      operation = With_body (request, body, operation);
      representation = Json_output response;
    }

let delete_no_content ?tags ?parameters ?security ?(error_responses = []) ?respond_error
    ~summary ~operation_id path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body_no_content (unit_request, fun () () -> operation);
      representation = Empty_output;
    }

let delete_no_content_with_auth ?tags ?parameters ?(error_responses = []) ?respond_error
    ~auth ~summary ~operation_id path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Authenticated auth;
      operation =
        Without_body_no_content (unit_request, fun context () -> operation context);
      representation = Empty_output;
    }

let delete_no_content_with_auth_request ?tags ?parameters ?(error_responses = [])
    ?respond_error ~auth ~request ~summary ~operation_id path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Authenticated auth;
      operation = Without_body_no_content (request, operation);
      representation = Empty_output;
    }

let delete_no_content_with_request ?tags ?parameters ?security ?(error_responses = [])
    ?respond_error ~request ~summary ~operation_id path operation =
  compile ?tags ?parameters ?respond_error ~error_responses ~summary ~operation_id path
    {
      meth = Delete_method;
      authentication = Unchecked (Option.value security ~default:No_security);
      operation = Without_body_no_content (request, fun () -> operation);
      representation = Empty_output;
    }

(** The grouped modules are the public route-building API. The functions they bind above
    are private implementation helpers, hidden by [endpoint.mli]. *)
module Json = struct
  let get = get_json
  let get_with_request = get_json_with_request
  let get_with_auth = get_json_with_auth
  let get_with_auth_request = get_json_with_auth_request
  let post = post_json
  let post_with_auth = post_json_with_auth
  let post_with_auth_request = post_json_with_auth_request
  let post_result = post_result_json
  let post_result_with_auth = post_result_json_with_auth
  let post_result_with_auth_request = post_result_json_with_auth_request
  let put_with_auth = put_json_with_auth
  let put_with_auth_request = put_json_with_auth_request
  let patch = patch_json
  let patch_with_request = patch_json_with_request
  let patch_with_auth = patch_json_with_auth
  let patch_with_auth_request = patch_json_with_auth_request
  let delete_with_auth = delete_json_with_auth
  let delete_with_auth_request = delete_json_with_auth_request
end

module No_content = struct
  let delete = delete_no_content
  let delete_with_request = delete_no_content_with_request
  let delete_with_auth = delete_no_content_with_auth
  let delete_with_auth_request = delete_no_content_with_auth_request
end

(** A configured endpoint family for RealWorld application use cases. Framework
    failures still use the normal HTTP responder, while operation failures keep
    their application type until this final delivery boundary. *)
module Application = struct
  let compile ?tags ?parameters ?error_responses ~summary
      ~operation_id path specification =
    compile_generic ?tags ?parameters ?error_responses
      ~respond_error:Realworld_http.respond_error
      ~respond_request_error:Realworld_http.respond_request_error
      ~respond_operation_error:Realworld_http.respond_application_error ~summary
      ~operation_id path specification

  module Json = struct
    let post_with_auth ?tags ?parameters ?error_responses ~auth ~summary ~operation_id
        ~body ~response path operation =
      compile ?tags ?parameters ?error_responses ~summary ~operation_id path
        {
          meth = Post_method;
          authentication = Authenticated auth;
          operation = With_body (unit_request, body, fun context () -> operation context);
          representation = Json_output response;
        }

    let get_with_auth_request ?tags ?parameters ?error_responses ~auth ~request
        ~summary ~operation_id ~response path operation =
      compile ?tags ?parameters ?error_responses ~summary ~operation_id path
        {
          meth = Get_method;
          authentication = Authenticated auth;
          operation = Without_body (request, operation);
          representation = Json_output response;
        }

    let post_result_with_auth_request ?tags ?parameters ?error_responses ~auth
        ~request ~summary ~operation_id ~response path operation =
      compile ?tags ?parameters ?error_responses ~summary ~operation_id path
        {
          meth = Post_method;
          authentication = Authenticated auth;
          operation = Without_body (request, operation);
          representation = Json_output response;
        }

    let delete_with_auth_request ?tags ?parameters ?error_responses ~auth ~request
        ~summary ~operation_id ~response path operation =
      compile ?tags ?parameters ?error_responses ~summary ~operation_id path
        {
          meth = Delete_method;
          authentication = Authenticated auth;
          operation = Without_body (request, operation);
          representation = Json_output response;
        }

    let post_with_auth_request ?tags ?parameters ?error_responses
        ~auth ~request ~summary ~operation_id ~body ~response path operation =
      compile ?tags ?parameters ?error_responses ~summary
        ~operation_id path
        {
          meth = Post_method;
          authentication = Authenticated auth;
          operation = With_body (request, body, operation);
          representation = Json_output response;
        }

    let put_with_auth_request ?tags ?parameters ?error_responses
        ~auth ~request ~summary ~operation_id ~body ~response path operation =
      compile ?tags ?parameters ?error_responses ~summary
        ~operation_id path
        {
          meth = Put_method;
          authentication = Authenticated auth;
          operation = With_body (request, body, operation);
          representation = Json_output response;
        }
  end

  module No_content = struct
    let delete_with_auth_request ?tags ?parameters ?error_responses ~auth ~request
        ~summary ~operation_id path operation =
      compile ?tags ?parameters ?error_responses ~summary ~operation_id path
        {
          meth = Delete_method;
          authentication = Authenticated auth;
          operation = Without_body_no_content (request, operation);
          representation = Empty_output;
        }
  end
end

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
let handler endpoint = endpoint.handler

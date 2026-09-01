type http_method = Api_contract.http_method
type parameter_location = Api_contract.parameter_location
type parameter = Api_contract.parameter
type response = Api_contract.response
type security = Api_contract.security = No_security | Required_token | Optional_token
type json_status = [ `OK | `Created | `Accepted ]
type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t

type policy = {
  error_responses : response list;
  respond_error : error_responder;
  respond_request_error : request_error_responder;
}

type ('context, 'request, 'output) handler =
  ('context, 'request, unit) Handler_context.t -> 'output App_effect.t

type ('context, 'request, 'input, 'output) body_handler =
  ('context, 'request, 'input) Handler_context.t -> 'output App_effect.t

type ('raw, 'validated) json_body = ('raw, 'validated) Api_codec.Request.t

type 'a json_response = {
  codec : 'a Api_codec.Response.t;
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
    | Policy : 'context Realworld_auth.policy -> 'context authentication

  type (_, _, _, _) operation =
    | Without_body :
        'request Request_decoder.t
        * (('context, 'request, unit) Handler_context.t -> 'output App_effect.t)
        -> (no_body, 'context, 'output, json_output) operation
    | With_body :
        'request Request_decoder.t
        * ('raw, 'input) json_body
        * (('context, 'request, 'input) Handler_context.t -> 'output App_effect.t)
        -> (has_body, 'context, 'output, json_output) operation
    | Without_body_no_content :
        'request Request_decoder.t
        * (('context, 'request, unit) Handler_context.t -> unit App_effect.t)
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

let policy ?(error_responses = []) ?(respond_error = Http.respond_error)
    ?(respond_request_error = Http.respond_request_error) () =
  { error_responses; respond_error; respond_request_error }

let default_policy = policy ()

let realworld_policy =
  policy ~error_responses:standard_error_responses
    ~respond_error:Realworld_http.respond_error
    ~respond_request_error:Realworld_http.respond_request_error ()

let json_response ?(status = `OK) ~description codec =
  {
    codec;
    response_status = (status :> Dream.status);
    response_description = description;
  }

let documented_json_response json =
  response
    ~status:(string_of_int (Dream.status_to_int json.response_status))
    ~description:json.response_description
    ~schema:(Api_codec.Response.schema json.codec)
    ()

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

let resolve_authentication : type context.
    context authentication -> Dream.request -> context App_effect.t =
 fun authentication request ->
  match authentication with Policy policy -> Realworld_auth.resolve policy request

let authentication_security : type context. context authentication -> security =
  function
  | Policy policy -> Realworld_auth.security policy

let method_value : type body. body endpoint_method -> http_method = function
  | Get_method -> `GET
  | Post_method -> `POST
  | Put_method -> `PUT
  | Patch_method -> `PATCH
  | Delete_method -> `DELETE

let compile ?tags ?(policy = default_policy) ?error_responses ?respond_error
    ?respond_request_error ~summary ~operation_id path specification =
  let error_responses = Option.value error_responses ~default:policy.error_responses in
  let respond_error = Option.value respond_error ~default:policy.respond_error in
  let respond_request_error =
    Option.value respond_request_error ~default:policy.respond_request_error
  in
  let compile_specification : type body context output representation.
      (body, context, output, representation) specification -> t =
   fun specification ->
    let security = authentication_security specification.authentication in
    let execute computation ~on_success request =
      let open Lwt.Syntax in
      let* result = computation in
      match result with
      | Ok value -> on_success value
      | Error error -> respond_error request error
    in
    let authenticate_and_decode decoder request =
      let open Lwt.Syntax in
      let* context = resolve_authentication specification.authentication request in
      match context with
      | Error error -> Lwt.return (Error error)
      | Ok context ->
          Request_decoder.decode decoder request
          |> Result.map (fun decoded -> (context, decoded))
          |> Lwt.return
    in
    let run_without_body decoder operation ~on_success request =
      let open Lwt.Syntax in
      let* prepared = authenticate_and_decode decoder request in
      match prepared with
      | Error error -> respond_error request error
      | Ok (context, decoded) ->
          let handler_context =
            Handler_context.create ~auth:context ~params:decoded ~body:() ~request
          in
          execute (operation handler_context) ~on_success request
    in
    let run_with_body decoder body operation ~on_success request =
      let open Lwt.Syntax in
      let* prepared = authenticate_and_decode decoder request in
      match prepared with
      | Error error -> respond_error request error
      | Ok (context, decoded_request) -> (
          let* decoded_body =
            Http.decode_body (Api_codec.Request.decode body) request
          in
          match decoded_body with
          | Error error -> respond_request_error request error
          | Ok raw -> (
              match Api_codec.Request.validate body raw with
              | Error errors -> respond_error request (App_error.Invalid_input errors)
              | Ok input ->
                  let handler_context =
                    Handler_context.create ~auth:context ~params:decoded_request
                      ~body:input ~request
                  in
                  execute (operation handler_context) ~on_success request))
    in
    let handler, decoder_parameters, request_schema, success_response, request_errors =
      match (specification.operation, specification.representation) with
      | Without_body (decoder, operation), Json_output response ->
          ( run_without_body decoder operation ~on_success:(fun value ->
                Http.json ~status:response.response_status
                  (Api_codec.Response.encode response.codec value)),
            Request_decoder.parameters decoder,
            None,
            documented_json_response response,
            [] )
      | With_body (decoder, body, operation), Json_output response ->
          ( run_with_body decoder body operation ~on_success:(fun value ->
                Http.json ~status:response.response_status
                  (Api_codec.Response.encode response.codec value)),
            Request_decoder.parameters decoder,
            Some (Api_codec.Request.schema body),
            documented_json_response response,
            json_request_error_responses )
      | Without_body_no_content (decoder, operation), Empty_output ->
          ( run_without_body decoder operation ~on_success:(fun () ->
                Dream.empty `No_Content),
            Request_decoder.parameters decoder,
            None,
            response ~status:"204" ~description:"No content" (),
            [] )
    in
    make ?tags ~parameters:decoder_parameters ~security
      ~meth:(method_value specification.meth)
      ~summary ~operation_id ?request_schema
      ~responses:((success_response :: error_responses) @ request_errors)
      path handler
  in
  compile_specification specification

let no_request = Request_decoder.succeed ()

let json_without_body meth ?tags ?policy ?error_responses ?respond_error ~auth ~request
    ~summary ~operation_id ~response path operation =
  compile ?tags ?policy ?error_responses ?respond_error ~summary ~operation_id path
    {
      meth;
      authentication = Policy auth;
      operation = Without_body (request, operation);
      representation = Json_output response;
    }

let json_with_body meth ?tags ?policy ?error_responses ?respond_error
    ?respond_request_error ~auth ~request ~summary ~operation_id ~body ~response path
    operation =
  compile ?tags ?policy ?error_responses ?respond_error ?respond_request_error ~summary
    ~operation_id path
    {
      meth;
      authentication = Policy auth;
      operation = With_body (request, body, operation);
      representation = Json_output response;
    }

module Json = struct
  let get ?tags ?policy ?error_responses ?respond_error ~auth ~request ~summary
      ~operation_id ~response path operation =
    json_without_body Get_method ?tags ?policy ?error_responses ?respond_error ~auth
      ~request ~summary ~operation_id ~response path operation

  let post_result ?tags ?policy ?error_responses ?respond_error ~auth ~request ~summary
      ~operation_id ~response path operation =
    json_without_body Post_method ?tags ?policy ?error_responses ?respond_error ~auth
      ~request ~summary ~operation_id ~response path operation

  let post ?tags ?policy ?error_responses ?respond_error ?respond_request_error ~auth
      ~request ~summary ~operation_id ~body ~response path operation =
    json_with_body Post_method ?tags ?policy ?error_responses ?respond_error
      ?respond_request_error ~auth ~request ~summary ~operation_id ~body ~response path
      operation

  let put ?tags ?policy ?error_responses ?respond_error ?respond_request_error ~auth
      ~request ~summary ~operation_id ~body ~response path operation =
    json_with_body Put_method ?tags ?policy ?error_responses ?respond_error
      ?respond_request_error ~auth ~request ~summary ~operation_id ~body ~response path
      operation

  let patch ?tags ?policy ?error_responses ?respond_error ?respond_request_error ~auth
      ~request ~summary ~operation_id ~body ~response path operation =
    json_with_body Patch_method ?tags ?policy ?error_responses ?respond_error
      ?respond_request_error ~auth ~request ~summary ~operation_id ~body ~response path
      operation

  let delete ?tags ?policy ?error_responses ?respond_error ~auth ~request ~summary
      ~operation_id ~response path operation =
    json_without_body Delete_method ?tags ?policy ?error_responses ?respond_error ~auth
      ~request ~summary ~operation_id ~response path operation
end

module No_content = struct
  let delete ?tags ?policy ?error_responses ?respond_error ~auth ~request ~summary
      ~operation_id path operation =
    compile ?tags ?policy ?error_responses ?respond_error ~summary ~operation_id path
      {
        meth = Delete_method;
        authentication = Policy auth;
        operation = Without_body_no_content (request, operation);
        representation = Empty_output;
      }
end

module Raw = struct
  let make = make

  let get ?tags ?parameters ?responses ~operation_id ~summary path handler =
    make ?tags ?parameters ?responses ~meth:`GET ~operation_id ~summary path handler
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

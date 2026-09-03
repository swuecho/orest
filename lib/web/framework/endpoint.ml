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
  request_error_responses : response list;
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
    | Policy : 'context Authentication.policy -> 'context authentication

  (* Each operation carries its typed route together with the handler the route's
     parameters are applied to. The route type is existential: only the compiled Dream
     handler escapes. *)
  type (_, _, _, _) operation =
    | Without_body :
        'request Request_decoder.t
        * ( 'route,
            ('context, 'request, unit) Handler_context.t -> 'output App_effect.t )
          Route.t
        * 'route
        -> (no_body, 'context, 'output, json_output) operation
    | With_body :
        'request Request_decoder.t
        * ('raw, 'input) json_body
        * ( 'route,
            ('context, 'request, 'input) Handler_context.t -> 'output App_effect.t )
          Route.t
        * 'route
        -> (has_body, 'context, 'output, json_output) operation
    | Without_body_no_content :
        'request Request_decoder.t
        * ( 'route,
            ('context, 'request, unit) Handler_context.t -> unit App_effect.t )
          Route.t
        * 'route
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

let status_string status = string_of_int (Dream.status_to_int status)

let documented_responses ?schema catalogue =
  List.map
    (fun (status, description) ->
      response ?schema ~status:(status_string status) ~description ())
    catalogue

let error_responses ?(schema = Http.error_schema) () =
  documented_responses ~schema Http.error_catalogue

let request_error_responses ?(schema = Http.error_schema) ?status () =
  documented_responses ~schema (Http.request_error_catalogue ?status ())

let policy ?(error_responses = error_responses ())
    ?(request_error_responses = request_error_responses ())
    ?(respond_error = Http.respond_error)
    ?(respond_request_error = Http.respond_request_error) () =
  { error_responses; request_error_responses; respond_error; respond_request_error }

let default_policy = policy ()

let json_response ?(status = `OK) ~description codec =
  {
    codec;
    response_status = (status :> Dream.status);
    response_description = description;
  }

let documented_json_response json =
  response
    ~status:(status_string json.response_status)
    ~description:json.response_description
    ~schema:(Api_codec.Response.schema json.codec)
    ()

let unexpected_exception ~operation_id exn =
  App_error.infrastructure_failure ~component:"handler" ~operation:operation_id
    ~kind:App_error.Unexpected ~diagnostic:(Printexc.to_string exn)

(* Exceptions escaping a handler never reach Dream's default error page. They are
   rendered by the endpoint's own error responder as an unexpected infrastructure
   failure, which logs the diagnostic and keeps the documented error format. Lwt
   cancellation is not an application failure and is propagated unchanged. *)
let guard ~operation_id ~respond_error handler request =
  Lwt.catch
    (fun () -> handler request)
    (function
      | Lwt.Canceled -> raise Lwt.Canceled
      | exn -> respond_error request (unexpected_exception ~operation_id exn))

let route_path_parameters path =
  String.split_on_char '/' path
  |> List.filter_map (fun segment ->
      if String.length segment > 1 && segment.[0] = ':' then
        Some (String.sub segment 1 (String.length segment - 1))
      else None)

(* Typed builders derive the pattern and the parameters from one [Route.t], so this check
   is trivially satisfied for them. It remains for [Raw] endpoints, whose pattern and
   declared parameters are independent strings: a mismatch becomes a startup failure
   instead of a runtime [Dream.param] exception or an incomplete OpenAPI document. *)
let check_path_parameters ~operation_id path (parameters : parameter list) =
  let declared =
    List.filter_map
      (fun (parameter : parameter) ->
        match parameter.location with `Path -> Some parameter.name | _ -> None)
      parameters
  in
  let route = route_path_parameters path in
  if List.sort compare declared <> List.sort compare route then
    invalid_arg
      (Printf.sprintf
         "endpoint %s: route %S has path parameters [%s] but the endpoint declares [%s]"
         operation_id path (String.concat "; " route) (String.concat "; " declared))

let make ?(tags = []) ?(parameters = []) ?request_schema
    ?(responses = [ response ~status:"200" ~description:"Successful response" () ])
    ?(security = No_security) ?(respond_error = Http.respond_error) ~meth ~operation_id
    ~summary path handler =
  check_path_parameters ~operation_id path parameters;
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
  { contract; handler = guard ~operation_id ~respond_error handler }

let resolve_authentication : type context.
    context authentication -> Dream.request -> context App_effect.t =
 fun authentication request ->
  match authentication with Policy policy -> Authentication.resolve policy request

let authentication_security : type context. context authentication -> security =
  function
  | Policy policy -> Authentication.security policy

let method_value : type body. body endpoint_method -> http_method = function
  | Get_method -> `GET
  | Post_method -> `POST
  | Put_method -> `PUT
  | Patch_method -> `PATCH
  | Delete_method -> `DELETE

let combine_input_errors left right =
  match (left, right) with
  | App_error.Invalid_input left, App_error.Invalid_input right ->
      App_error.Invalid_input (left @ right)
  | error, _ -> error

(* Path parameters and query/header parameters are decoded independently so that a
   request with several invalid inputs reports all of them in one response. *)
let decode_inputs route decoder handler request =
  match (Route.apply route request handler, Request_decoder.decode decoder request) with
  | Ok operation, Ok decoded -> Ok (operation, decoded)
  | Error route_error, Error request_error ->
      Error (combine_input_errors route_error request_error)
  | Error error, Ok _ | Ok _, Error error -> Error error

let compile ?tags ?(policy = default_policy) ~summary ~operation_id specification =
  let { error_responses; respond_error; respond_request_error; _ } = policy in
  let compile_specification : type body context output representation.
      (body, context, output, representation) specification -> t =
   fun specification ->
    let security = authentication_security specification.authentication in
    (* A public endpoint never authenticates, so it cannot answer 401, and it has no
       principal to refuse, so it cannot answer 403. Documenting them anyway would tell
       clients to handle states the endpoint cannot produce. *)
    let error_responses =
      match security with
      | No_security ->
          List.filter
            (fun (response : response) ->
              not (List.mem response.status [ "401"; "403" ]))
            error_responses
      | Required_token | Optional_token -> error_responses
    in
    let execute computation ~on_success request =
      let open Lwt.Syntax in
      let* result = computation in
      match result with
      | Ok value -> on_success value
      | Error error -> respond_error request error
    in
    let authenticate_and_decode route decoder handler request =
      let open Lwt.Syntax in
      let* context = resolve_authentication specification.authentication request in
      match context with
      | Error error -> Lwt.return (Error error)
      | Ok context ->
          decode_inputs route decoder handler request
          |> Result.map (fun (operation, decoded) -> (context, operation, decoded))
          |> Lwt.return
    in
    let run_without_body route decoder handler ~on_success request =
      let open Lwt.Syntax in
      let* prepared = authenticate_and_decode route decoder handler request in
      match prepared with
      | Error error -> respond_error request error
      | Ok (context, operation, decoded) ->
          let handler_context =
            Handler_context.create ~auth:context ~params:decoded ~body:()
          in
          execute (operation handler_context) ~on_success request
    in
    let run_with_body route decoder body handler ~on_success request =
      let open Lwt.Syntax in
      let* prepared = authenticate_and_decode route decoder handler request in
      match prepared with
      | Error error -> respond_error request error
      | Ok (context, operation, decoded_request) -> (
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
                      ~body:input
                  in
                  execute (operation handler_context) ~on_success request))
    in
    let encode response value =
      Http.json ~status:response.response_status
        (Api_codec.Response.encode response.codec value)
    in
    let pattern, handler, parameters, request_schema, success_response, request_errors =
      match (specification.operation, specification.representation) with
      | Without_body (decoder, route, operation), Json_output response ->
          ( Route.pattern route,
            run_without_body route decoder operation ~on_success:(encode response),
            Route.parameters route @ Request_decoder.parameters decoder,
            None,
            documented_json_response response,
            [] )
      | With_body (decoder, body, route, operation), Json_output response ->
          ( Route.pattern route,
            run_with_body route decoder body operation ~on_success:(encode response),
            Route.parameters route @ Request_decoder.parameters decoder,
            Some (Api_codec.Request.schema body),
            documented_json_response response,
            policy.request_error_responses )
      | Without_body_no_content (decoder, route, operation), Empty_output ->
          ( Route.pattern route,
            run_without_body route decoder operation ~on_success:(fun () ->
                Dream.empty `No_Content),
            Route.parameters route @ Request_decoder.parameters decoder,
            None,
            response ~status:"204" ~description:"No content" (),
            [] )
    in
    (* A request error may share a status with an application error, as RealWorld's
       422 for malformed JSON does; the catalogue documents each status once. *)
    let documented (responses : response list) (candidate : response) =
      not
        (List.exists
           (fun (response : response) -> response.status = candidate.status)
           responses)
    in
    let responses = success_response :: error_responses in
    let request_errors = List.filter (documented responses) request_errors in
    make ?tags ~parameters ~security ~respond_error
      ~meth:(method_value specification.meth)
      ~summary ~operation_id ?request_schema ~responses:(responses @ request_errors)
      pattern handler
  in
  compile_specification specification

let no_request = Request_decoder.succeed ()

let json_without_body meth ?tags ?policy ~auth ~request ~summary ~operation_id ~response
    route operation =
  compile ?tags ?policy ~summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = Without_body (request, route, operation);
      representation = Json_output response;
    }

let json_with_body meth ?tags ?policy ~auth ~request ~summary ~operation_id ~body
    ~response route operation =
  compile ?tags ?policy ~summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = With_body (request, body, route, operation);
      representation = Json_output response;
    }

module Json = struct
  let get ?tags ?policy ~auth ~request ~summary ~operation_id ~response path operation =
    json_without_body Get_method ?tags ?policy ~auth ~request ~summary ~operation_id
      ~response path operation

  let post_result ?tags ?policy ~auth ~request ~summary ~operation_id ~response path
      operation =
    json_without_body Post_method ?tags ?policy ~auth ~request ~summary ~operation_id
      ~response path operation

  let post ?tags ?policy ~auth ~request ~summary ~operation_id ~body ~response path
      operation =
    json_with_body Post_method ?tags ?policy ~auth ~request ~summary ~operation_id ~body
      ~response path operation

  let put ?tags ?policy ~auth ~request ~summary ~operation_id ~body ~response path
      operation =
    json_with_body Put_method ?tags ?policy ~auth ~request ~summary ~operation_id ~body
      ~response path operation

  let patch ?tags ?policy ~auth ~request ~summary ~operation_id ~body ~response path
      operation =
    json_with_body Patch_method ?tags ?policy ~auth ~request ~summary ~operation_id
      ~body ~response path operation

  let delete ?tags ?policy ~auth ~request ~summary ~operation_id ~response path
      operation =
    json_without_body Delete_method ?tags ?policy ~auth ~request ~summary ~operation_id
      ~response path operation
end

module No_content = struct
  let delete ?tags ?policy ~auth ~request ~summary ~operation_id route operation =
    compile ?tags ?policy ~summary ~operation_id
      {
        meth = Delete_method;
        authentication = Policy auth;
        operation = Without_body_no_content (request, route, operation);
        representation = Empty_output;
      }
end

module Raw = struct
  let make ?tags ?parameters ?request_schema ?responses ?security ~meth ~operation_id
      ~summary path handler =
    make ?tags ?parameters ?request_schema ?responses ?security ~meth ~operation_id
      ~summary path handler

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

(* Two endpoints on one method and path shadow each other in the router, and two sharing
   an operation id collide in the OpenAPI document. Both are silent at runtime, so they
   are rejected whenever an endpoint list is assembled into routes or contracts. *)
let check_unique endpoints =
  let describe (endpoint : t) =
    Printf.sprintf "%s %s (%s)"
      (String.uppercase_ascii (Openapi_document.method_name endpoint.contract.meth))
      endpoint.contract.path endpoint.contract.operation_id
  in
  let conflict kind endpoint previous =
    invalid_arg
      (Printf.sprintf "duplicate %s: %s conflicts with %s" kind (describe endpoint)
         (describe previous))
  in
  let rec loop routes operation_ids = function
    | [] -> ()
    | (endpoint : t) :: rest ->
        let route = (endpoint.contract.meth, endpoint.contract.path) in
        Option.iter (conflict "route" endpoint) (List.assoc_opt route routes);
        Option.iter
          (conflict "operation id" endpoint)
          (List.assoc_opt endpoint.contract.operation_id operation_ids);
        loop ((route, endpoint) :: routes)
          ((endpoint.contract.operation_id, endpoint) :: operation_ids)
          rest
  in
  loop [] [] endpoints

let dream_routes endpoints =
  check_unique endpoints;
  List.map dream_route endpoints

let contract endpoint = endpoint.contract

let contracts endpoints =
  check_unique endpoints;
  List.map contract endpoints

let handler endpoint = endpoint.handler

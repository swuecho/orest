type http_method = Api_contract.http_method
type parameter = Api_contract.parameter
type response = Api_contract.response

(* A successful response header carries its OpenAPI metadata together with a value
   derived from the endpoint's output, so [Location] and [ETag] can depend on the
   created or returned resource. [response_header] fixes the value; 
   [derived_response_header] computes it. *)
type 'output response_header = {
  header_name : string;
  header_description : string option;
  header_schema : Yojson.Safe.t;
  header_value : 'output -> string;
}

type security = Api_contract.security =
  | No_security
  | Required_token of Api_contract.security_scheme
  | Optional_token of Api_contract.security_scheme

(* 204 and 205 must not carry a body, so they are excluded from JSON responses and use
   the [No_content] builders instead. *)
type json_status =
  [ `OK | `Created | `Accepted | `Non_Authoritative_Information | `Partial_Content ]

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
  response_headers : 'a response_header list;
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
    | Patch_method : 'body endpoint_method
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
    | With_optional_body :
        'request Request_decoder.t
        * ('raw, 'input) json_body
        * ( 'route,
            ('context, 'request, 'input option) Handler_context.t ->
            'output App_effect.t )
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
    | Empty_output : unit response_header list -> (unit, empty_output) representation

  type ('body, 'context, 'output, 'representation) specification = {
    meth : 'body endpoint_method;
    authentication : 'context authentication;
    operation : ('body, 'context, 'output, 'representation) operation;
    representation : ('output, 'representation) representation;
  }
end

open Internal

let response ?headers ?schema ~status ~description () =
  ({ status; description; schema; headers = Option.value ~default:[] headers }
    : response)

let response_header ?description ?(schema = `Assoc [ ("type", `String "string") ]) ~name
    ~value () =
  {
    header_name = name;
    header_description = description;
    header_schema = schema;
    header_value = (fun _ -> value);
  }

let derived_response_header ?description
    ?(schema = `Assoc [ ("type", `String "string") ]) ~name ~value () =
  {
    header_name = name;
    header_description = description;
    header_schema = schema;
    header_value = value;
  }

(* The contract keeps the header's name, description, and schema; the value is only
   meaningful at runtime, so the documented copy carries an empty one. *)
let document_header (header : 'output response_header) : Api_contract.response_header =
  {
    Api_contract.header_name = header.header_name;
    header_value = "";
    header_description = header.header_description;
    header_schema = header.header_schema;
  }

let emit_headers headers output =
  List.map
    (fun (header : 'output response_header) ->
      (header.header_name, header.header_value output))
    headers

let status_string status = string_of_int (Dream.status_to_int status)

let documented_responses ?schema catalogue =
  List.map
    (fun (status, description) ->
      response ?schema ~status:(status_string status) ~description ())
    catalogue

let error_responses ?(schema = Error_policy.error_schema) () =
  documented_responses ~schema (Error_policy.error_catalogue ())

let request_error_responses ?(schema = Error_policy.error_schema) ?status () =
  documented_responses ~schema (Error_policy.request_error_catalogue ?status ())

let policy ?(error_responses = error_responses ())
    ?(request_error_responses = request_error_responses ())
    ?(respond_error = Error_policy.respond_error)
    ?(respond_request_error = Error_policy.respond_request_error) () =
  { error_responses; request_error_responses; respond_error; respond_request_error }

let json_policy ?request_error_status ~schema ~error_body ~request_error_body () =
  policy ~error_responses:(error_responses ~schema ())
    ~request_error_responses:
      (request_error_responses ~schema ?status:request_error_status ())
    ~respond_error:(Error_policy.error_responder ~body:error_body)
    ~respond_request_error:
      (Error_policy.request_error_responder ?status:request_error_status
         ~body:request_error_body)
    ()

(* The default policy is recomputed for each endpoint, after the application has had a
   chance to call {!Error_policy.register}, so registered statuses appear in the
   generated contract. A group holds [None] rather than a snapshot so an endpoint that
   does not override the policy still picks up the registration-time default when it is
   compiled. *)
let default_policy () = policy ()

type group = { prefix : string list; tags : string list; policy : policy option }

let group ?(prefix = []) ?(tags = []) ?policy () =
  ignore (Route.prefix prefix Route.root);
  { prefix; tags; policy }

let grouped group tags policy route =
  match group with
  | None -> (tags, policy, route)
  | Some group ->
      ( Some (Option.value tags ~default:group.tags),
        (match policy with Some policy -> Some policy | None -> group.policy),
        Route.prefix group.prefix route )

let json_response ?(status = `OK) ?(headers = []) ~description codec =
  {
    codec;
    response_status = (status :> Dream.status);
    response_description = description;
    response_headers = headers;
  }

let documented_json_response json =
  response
    ~headers:(List.map document_header json.response_headers)
    ~status:(status_string json.response_status)
    ~description:json.response_description
    ~schema:(Api_codec.Response.schema json.codec)
    ()

(* Exceptions escaping a handler never reach Dream's default error page. They are
   rendered by the endpoint's own error responder as an unexpected infrastructure
   failure labelled with the operation id, which logs the diagnostic and keeps the
   documented error format. Lwt cancellation is propagated unchanged. *)
let guard ~operation_id ~respond_error handler =
  Error_policy.guard ~respond:respond_error ~component:"handler" ~operation:operation_id
    handler

let location_name = function `Path -> "path" | `Query -> "query" | `Header -> "header"

(* OpenAPI requires (name, in) to be unique per operation, and two query parameters of
   one name would be decoded twice with the second silently winning. *)
let check_unique_parameters ~operation_id (parameters : parameter list) =
  let rec loop seen = function
    | [] -> ()
    | (parameter : parameter) :: rest ->
        let key = (parameter.name, parameter.location) in
        if List.mem key seen then
          invalid_arg
            (Printf.sprintf "endpoint %s: %s parameter %S is declared twice"
               operation_id
               (location_name parameter.location)
               parameter.name);
        loop (key :: seen) rest
  in
  loop [] parameters

let make ?description ?(deprecated = false) ~tags ~parameters ~request_body ~responses
    ~security ~respond_error ~meth ~operation_id ~summary path handler =
  check_unique_parameters ~operation_id parameters;
  let contract : Api_contract.operation =
    {
      meth;
      path;
      tags;
      summary;
      description;
      operation_id;
      deprecated;
      parameters;
      request_body;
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

let compile ?tags ?(policy = default_policy ()) ?description ?(deprecated = false)
    ~summary ~operation_id specification =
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
      | Required_token _ | Optional_token _ -> error_responses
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
            Request_body.decode_body (Api_codec.Request.decode body) request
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
    let run_with_optional_body route decoder body handler ~on_success request =
      let open Lwt.Syntax in
      let* prepared = authenticate_and_decode route decoder handler request in
      match prepared with
      | Error error -> respond_error request error
      | Ok (context, operation, decoded_request) -> (
          let* decoded_body =
            Request_body.decode_optional_body (Api_codec.Request.decode body) request
          in
          match decoded_body with
          | Error error -> respond_request_error request error
          | Ok None ->
              let handler_context =
                Handler_context.create ~auth:context ~params:decoded_request ~body:None
              in
              execute (operation handler_context) ~on_success request
          | Ok (Some raw) -> (
              match Api_codec.Request.validate body raw with
              | Error errors -> respond_error request (App_error.Invalid_input errors)
              | Ok input ->
                  let handler_context =
                    Handler_context.create ~auth:context ~params:decoded_request
                      ~body:(Some input)
                  in
                  execute (operation handler_context) ~on_success request))
    in
    let encode : type a. a json_response -> a -> Dream.response Lwt.t =
     fun response value ->
      Dream.json ~status:response.response_status
        ~headers:(emit_headers response.response_headers value)
        (Yojson.Safe.to_string (Api_codec.Response.encode response.codec value))
    in
    let pattern, handler, parameters, request_body, success_response, request_errors =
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
            Some
              { Api_contract.schema = Api_codec.Request.schema body; required = true },
            documented_json_response response,
            policy.request_error_responses )
      | With_optional_body (decoder, body, route, operation), Json_output response ->
          ( Route.pattern route,
            run_with_optional_body route decoder body operation
              ~on_success:(encode response),
            Route.parameters route @ Request_decoder.parameters decoder,
            Some
              { Api_contract.schema = Api_codec.Request.schema body; required = false },
            documented_json_response response,
            policy.request_error_responses )
      | Without_body_no_content (decoder, route, operation), Empty_output headers ->
          ( Route.pattern route,
            run_without_body route decoder operation ~on_success:(fun () ->
                Dream.empty ~headers:(emit_headers headers ()) `No_Content),
            Route.parameters route @ Request_decoder.parameters decoder,
            None,
            response
              ~headers:(List.map document_header headers)
              ~status:"204" ~description:"No content" (),
            [] )
    in
    (* A request error may share a status with an application error, for example when
       malformed JSON is answered with 422; the catalogue documents each status once. *)
    let documented (responses : response list) (candidate : response) =
      not
        (List.exists
           (fun (response : response) -> response.status = candidate.status)
           responses)
    in
    let responses = success_response :: error_responses in
    let request_errors = List.filter (documented responses) request_errors in
    make
      ~tags:(Option.value tags ~default:[])
      ~parameters ~security ~respond_error
      ~meth:(method_value specification.meth)
      ~summary ~operation_id ~request_body ~responses:(responses @ request_errors)
      ?description ~deprecated pattern handler
  in
  compile_specification specification

let no_request = Request_decoder.succeed ()

let json_without_body meth ?group ?tags ?policy ?description ?deprecated ~auth ~request
    ~summary ~operation_id ~response route operation =
  let tags, policy, route = grouped group tags policy route in
  compile ?tags ?policy ?description ?deprecated ~summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = Without_body (request, route, operation);
      representation = Json_output response;
    }

let json_with_body meth ?group ?tags ?policy ?description ?deprecated ~auth ~request
    ~summary ~operation_id ~body ~response route operation =
  let tags, policy, route = grouped group tags policy route in
  compile ?tags ?policy ?description ?deprecated ~summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = With_body (request, body, route, operation);
      representation = Json_output response;
    }

let json_with_optional_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ~request ~summary ~operation_id ~body ~response route operation =
  let tags, policy, route = grouped group tags policy route in
  compile ?tags ?policy ?description ?deprecated ~summary ~operation_id
    {
      meth;
      authentication = Policy auth;
      operation = With_optional_body (request, body, route, operation);
      representation = Json_output response;
    }

module Json = struct
  let get ?group ?tags ?policy ?description ?deprecated ~auth ~request ~summary
      ~operation_id ~response path operation =
    json_without_body Get_method ?group ?tags ?policy ?description ?deprecated ~auth
      ~request ~summary ~operation_id ~response path operation

  let post_result ?group ?tags ?policy ?description ?deprecated ~auth ~request ~summary
      ~operation_id ~response path operation =
    json_without_body Post_method ?group ?tags ?policy ?description ?deprecated ~auth
      ~request ~summary ~operation_id ~response path operation

  let post ?group ?tags ?policy ?description ?deprecated ~auth ~request ~summary
      ~operation_id ~body ~response path operation =
    json_with_body Post_method ?group ?tags ?policy ?description ?deprecated ~auth
      ~request ~summary ~operation_id ~body ~response path operation

  let put ?group ?tags ?policy ?description ?deprecated ~auth ~request ~summary
      ~operation_id ~body ~response path operation =
    json_with_body Put_method ?group ?tags ?policy ?description ?deprecated ~auth
      ~request ~summary ~operation_id ~body ~response path operation

  let patch ?group ?tags ?policy ?description ?deprecated ~auth ~request ~summary
      ~operation_id ~body ~response path operation =
    json_with_body Patch_method ?group ?tags ?policy ?description ?deprecated ~auth
      ~request ~summary ~operation_id ~body ~response path operation

  let post_optional ?group ?tags ?policy ?description ?deprecated ~auth ~request
      ~summary ~operation_id ~body ~response path operation =
    json_with_optional_body Post_method ?group ?tags ?policy ?description ?deprecated
      ~auth ~request ~summary ~operation_id ~body ~response path operation

  let put_optional ?group ?tags ?policy ?description ?deprecated ~auth ~request ~summary
      ~operation_id ~body ~response path operation =
    json_with_optional_body Put_method ?group ?tags ?policy ?description ?deprecated
      ~auth ~request ~summary ~operation_id ~body ~response path operation

  let patch_optional ?group ?tags ?policy ?description ?deprecated ~auth ~request
      ~summary ~operation_id ~body ~response path operation =
    json_with_optional_body Patch_method ?group ?tags ?policy ?description ?deprecated
      ~auth ~request ~summary ~operation_id ~body ~response path operation

  let delete ?group ?tags ?policy ?description ?deprecated ~auth ~request ~summary
      ~operation_id ~response path operation =
    json_without_body Delete_method ?group ?tags ?policy ?description ?deprecated ~auth
      ~request ~summary ~operation_id ~response path operation
end

module No_content = struct
  let make meth ?group ?tags ?policy ?headers ?description ?deprecated ~auth ~request
      ~summary ~operation_id route operation =
    let tags, policy, route = grouped group tags policy route in
    compile ?tags ?policy ?description ?deprecated ~summary ~operation_id
      {
        meth;
        authentication = Policy auth;
        operation = Without_body_no_content (request, route, operation);
        representation = Empty_output (Option.value ~default:[] headers);
      }

  let get ?group ?tags ?policy ?headers ?description ?deprecated ~auth ~request ~summary
      ~operation_id route operation =
    make Get_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ~request ~summary ~operation_id route operation

  let post ?group ?tags ?policy ?headers ?description ?deprecated ~auth ~request
      ~summary ~operation_id route operation =
    make Post_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ~request ~summary ~operation_id route operation

  let put ?group ?tags ?policy ?headers ?description ?deprecated ~auth ~request ~summary
      ~operation_id route operation =
    make Put_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ~request ~summary ~operation_id route operation

  let patch ?group ?tags ?policy ?headers ?description ?deprecated ~auth ~request
      ~summary ~operation_id route operation =
    make Patch_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ~request ~summary ~operation_id route operation

  let delete ?group ?tags ?policy ?headers ?description ?deprecated ~auth ~request
      ~summary ~operation_id route operation =
    make Delete_method ?group ?tags ?policy ?headers ?description ?deprecated ~auth
      ~request ~summary ~operation_id route operation
end

module Controller = struct
  module Make (Config : sig
    type context

    val auth : context Authentication.policy
    val group : group option
  end) =
  struct
    let get ?tags ?policy ?description ?deprecated ~request ~summary ~operation_id
        ~response route handler =
      Json.get ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ~request ~summary ~operation_id ~response route handler

    let post_result ?tags ?policy ?description ?deprecated ~request ~summary
        ~operation_id ~response route handler =
      Json.post_result ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ~request ~summary ~operation_id ~response route handler

    let post ?tags ?policy ?description ?deprecated ~request ~summary ~operation_id
        ~body ~response route handler =
      Json.post ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ~request ~summary ~operation_id ~body ~response route handler

    let put ?tags ?policy ?description ?deprecated ~request ~summary ~operation_id ~body
        ~response route handler =
      Json.put ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ~request ~summary ~operation_id ~body ~response route handler

    let patch ?tags ?policy ?description ?deprecated ~request ~summary ~operation_id
        ~body ~response route handler =
      Json.patch ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ~request ~summary ~operation_id ~body ~response route handler

    let delete ?tags ?policy ?description ?deprecated ~request ~summary ~operation_id
        ~response route handler =
      Json.delete ?group:Config.group ~auth:Config.auth ?tags ?policy ?description
        ?deprecated ~request ~summary ~operation_id ~response route handler

    let delete_no_content ?tags ?policy ?headers ?description ?deprecated ~request
        ~summary ~operation_id route handler =
      No_content.delete ?group:Config.group ~auth:Config.auth ?tags ?policy ?headers
        ?description ?deprecated ~request ~summary ~operation_id route handler
  end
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

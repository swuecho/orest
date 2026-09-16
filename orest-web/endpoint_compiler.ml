(* The typed endpoint compiler: the indexed specification type whose constructors make
   illegal method/body/response combinations unrepresentable, and the single [compile]
   pass that turns one into a Dream handler plus an OpenAPI operation. The public
   builders and router helpers live in {!Endpoint}. *)

open Endpoint_types
open Response

type http_method = Api_contract.http_method
type parameter = Api_contract.parameter

type security = Api_contract.security =
  | No_security
  | Required_token of Api_contract.security_scheme
  | Optional_token of Api_contract.security_scheme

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
        * int option
        * ( 'route,
            ('context, 'request, 'input) Handler_context.t -> 'output App_effect.t )
          Route.t
        * 'route
        -> (has_body, 'context, 'output, json_output) operation
    | With_optional_body :
        'request Request_decoder.t
        * ('raw, 'input) json_body
        * int option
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
    | Empty_output : unit header list -> (unit, empty_output) representation

  type ('body, 'context, 'output, 'representation) specification = {
    meth : 'body endpoint_method;
    authentication : 'context authentication;
    operation : ('body, 'context, 'output, 'representation) operation;
    representation : ('output, 'representation) representation;
  }
end

open Internal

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
  let guarded = guard ~operation_id ~respond_error handler in
  {
    contract;
    handler =
      (fun request ->
        Endpoint_operation.set request ~operation_id ~route:path;
        guarded request);
  }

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
  match
    (Route.apply route request handler, Request_decoder.decode_lazy decoder request)
  with
  | Ok operation, Ok decoded -> Ok (operation, decoded)
  | Error route_error, Error request_error ->
      Error (combine_input_errors route_error request_error)
  | Error error, Ok _ | Ok _, Error error -> Error error

(* A default summary for an endpoint that omits one: [listTeamMembers] reads as
   "List team members". An explicit summary always wins, so this only removes the
   boilerplate for endpoints whose operation id already reads as a sentence. *)
let humanize_operation_id operation_id =
  let buffer = Buffer.create (String.length operation_id + 8) in
  String.iteri
    (fun index character ->
      match character with
      | 'A' .. 'Z' ->
          if index > 0 then Buffer.add_char buffer ' ';
          Buffer.add_char buffer (Char.lowercase_ascii character)
      | character -> Buffer.add_char buffer character)
    operation_id;
  let text = Buffer.contents buffer in
  if String.length text = 0 then text
  else
    String.make 1 (Char.uppercase_ascii text.[0])
    ^ String.sub text 1 (String.length text - 1)

let compile ?tags ?(policy = Policy.Internal.default ()) ?description
    ?(deprecated = false) ?summary ~operation_id specification =
  let summary = Option.value summary ~default:(humanize_operation_id operation_id) in
  let error_responses = Policy.Internal.catalogue policy in
  let respond_error = Policy.Internal.respond_error policy in
  let respond_request_error = Policy.Internal.respond_request_error policy in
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
            (fun (response : Response.t) ->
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
            Handler_context.create_lazy ~auth:context ~params:decoded ~body:()
          in
          execute (operation handler_context) ~on_success request
    in
    let run_with_body route decoder body max_bytes handler ~on_success request =
      let open Lwt.Syntax in
      let* prepared = authenticate_and_decode route decoder handler request in
      match prepared with
      | Error error -> respond_error request error
      | Ok (context, operation, decoded_request) -> (
          let* decoded_body =
            Request_body.decode_body ?max_bytes (Api_codec.Request.decode body) request
          in
          match decoded_body with
          | Error error -> respond_request_error request error
          | Ok raw -> (
              match Api_codec.Request.validate body raw with
              | Error errors -> respond_error request (App_error.Invalid_input errors)
              | Ok input ->
                  let handler_context =
                    Handler_context.create_lazy ~auth:context ~params:decoded_request
                      ~body:input
                  in
                  execute (operation handler_context) ~on_success request))
    in
    let run_with_optional_body route decoder body max_bytes handler ~on_success request
        =
      let open Lwt.Syntax in
      let* prepared = authenticate_and_decode route decoder handler request in
      match prepared with
      | Error error -> respond_error request error
      | Ok (context, operation, decoded_request) -> (
          let* decoded_body =
            Request_body.decode_optional_body ?max_bytes
              (Api_codec.Request.decode body)
              request
          in
          match decoded_body with
          | Error error -> respond_request_error request error
          | Ok None ->
              let handler_context =
                Handler_context.create_lazy ~auth:context ~params:decoded_request
                  ~body:None
              in
              execute (operation handler_context) ~on_success request
          | Ok (Some raw) -> (
              match Api_codec.Request.validate body raw with
              | Error errors -> respond_error request (App_error.Invalid_input errors)
              | Ok input ->
                  let handler_context =
                    Handler_context.create_lazy ~auth:context ~params:decoded_request
                      ~body:(Some input)
                  in
                  execute (operation handler_context) ~on_success request))
    in
    let encode : type a. a json_response -> a -> Dream.response Lwt.t =
     fun response value ->
      Dream.json ~status:(Response.Internal.status response)
        ~headers:(Response.Internal.emit_headers (Response.Internal.headers response) value)
        (Yojson.Safe.to_string
           (Api_codec.Response.encode (Response.Internal.codec response) value))
    in
    let pattern, handler, parameters, request_body, success_response, request_errors =
      match (specification.operation, specification.representation) with
      | Without_body (decoder, route, operation), Json_output response ->
          ( Route.pattern route,
            run_without_body route decoder operation ~on_success:(encode response),
            Route.parameters route @ Request_decoder.parameters decoder,
            None,
            Response.Internal.documented_json_response response,
            [] )
      | With_body (decoder, body, max_bytes, route, operation), Json_output response ->
          ( Route.pattern route,
            run_with_body route decoder body max_bytes operation
              ~on_success:(encode response),
            Route.parameters route @ Request_decoder.parameters decoder,
            Some
              { Api_contract.schema = Api_codec.Request.schema body; required = true },
            Response.Internal.documented_json_response response,
            Policy.Internal.request_catalogue policy )
      | ( With_optional_body (decoder, body, max_bytes, route, operation),
          Json_output response ) ->
          ( Route.pattern route,
            run_with_optional_body route decoder body max_bytes operation
              ~on_success:(encode response),
            Route.parameters route @ Request_decoder.parameters decoder,
            Some
              { Api_contract.schema = Api_codec.Request.schema body; required = false },
            Response.Internal.documented_json_response response,
            Policy.Internal.request_catalogue policy )
      | Without_body_no_content (decoder, route, operation), Empty_output headers ->
          ( Route.pattern route,
            run_without_body route decoder operation ~on_success:(fun () ->
                Dream.empty
                  ~headers:(Response.Internal.emit_headers headers ())
                  `No_Content),
            Route.parameters route @ Request_decoder.parameters decoder,
            None,
            Response.documented
              ~headers:(List.map Response.Internal.document_header headers)
              ~status:"204" ~description:"No content" (),
            [] )
    in
    (* A request error may share a status with an application error, for example when
       malformed JSON is answered with 422; the catalogue documents each status once. *)
    let documented (responses : Response.t list) (candidate : Response.t) =
      not
        (List.exists
           (fun (response : Response.t) -> response.status = candidate.status)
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

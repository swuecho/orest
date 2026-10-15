(* Type-safe endpoint construction: one builder per method, and the single [compile]
   pass that turns a route, decoders, a handler, and a response into a Dream handler plus
   an OpenAPI operation.

   A handler receives its inputs as curried arguments: the authentication context first,
   then the validated body when the endpoint declares one, then the decoded query and
   header parameters. The route's path parameters are applied ahead of all of them.

   Parameters arrive as a [Lazy.t]. They are parsed and validated before the handler
   runs, and only the successful value is deferred. The deferral is what lets an endpoint
   that declares no [~request] omit it entirely: the builder's default is the polymorphic
   {!Request_decoder.no_input}, which has no value to produce, and a handler that ignores
   the argument never asks for one. *)

type ('context, 'request, 'output) handler =
  'context -> 'request Lazy.t -> 'output App_effect.t

type ('context, 'request, 'input, 'output) body_handler =
  'context -> 'input -> 'request Lazy.t -> 'output App_effect.t

type t = { contract : Api_contract.operation; handler : Dream.handler }

(* The route, its handler, and the decoders that feed it. The route type is existential:
   only the compiled Dream handler escapes. Whether a method may carry a body is decided
   by which builder constructs the operation. *)
type (_, _) operation =
  | Without_body :
      'request Request_decoder.t
      * ('route, ('context, 'request, 'output) handler) Route.t
      * 'route
      -> ('context, 'output) operation
  | With_body :
      'request Request_decoder.t
      * ('raw, 'input) Api_codec.Request.t
      * int option
      * ('route, ('context, 'request, 'input, 'output) body_handler) Route.t
      * 'route
      -> ('context, 'output) operation

let location_name = function `Path -> "path" | `Query -> "query" | `Header -> "header"

(* OpenAPI requires (name, in) to be unique per operation, and two query parameters of
   one name would be decoded twice with the second silently winning. *)
let check_unique_parameters ~operation_id (parameters : Api_contract.parameter list) =
  let rec loop seen = function
    | [] -> ()
    | (parameter : Api_contract.parameter) :: rest ->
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

(* A default summary for an endpoint that omits one: [listTeamMembers] reads as
   "List team members". An explicit summary always wins. *)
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
  String.capitalize_ascii (Buffer.contents buffer)

(* Path parameters and query/header parameters are decoded independently so that a
   request with several invalid inputs reports all of them in one response. *)
let decode_inputs route decoder handler request =
  match
    (Route.apply route request handler, Request_decoder.decode_lazy decoder request)
  with
  | Ok applied, Ok decoded -> Ok (applied, decoded)
  | Error (App_error.Invalid_input left), Error (App_error.Invalid_input right) ->
      Error (App_error.Invalid_input (left @ right))
  | Error error, _ | _, Error error -> Error error

(* The codec's presence decides whether the body is read at all and what an absent body
   means, so one path serves required, optional, and ignored bodies. *)
let read_body body max_bytes request =
  let open Lwt.Syntax in
  let decode = Api_codec.Request.decode body in
  let validate raw =
    Api_codec.Request.validate body raw
    |> Result.map_error (fun errors -> `App (App_error.Invalid_input errors))
  in
  match Api_codec.Request.presence body with
  | Api_codec.Request.Ignored value -> Lwt.return (Ok value)
  | Api_codec.Request.Required -> (
      let+ decoded = Request_body.decode_body ?max_bytes decode request in
      match decoded with
      | Error error -> Error (`Request error)
      | Ok raw -> validate raw)
  | Api_codec.Request.Optional absent -> (
      let+ decoded = Request_body.decode_optional_body ?max_bytes decode request in
      match decoded with
      | Error error -> Error (`Request error)
      | Ok None -> Ok absent
      | Ok (Some raw) -> validate raw)

(* The request body and its error responses as documented. A request error may share a
   status with an application error, for example when malformed JSON is answered with
   422; the catalogue documents each status once. *)
let document_body body ~policy =
  let documented required =
    ( Some { Api_contract.schema = Api_codec.Request.schema body; required },
      Error_policy.request_error_responses policy )
  in
  match Api_codec.Request.presence body with
  | Api_codec.Request.Required -> documented true
  | Api_codec.Request.Optional _ -> documented false
  | Api_codec.Request.Ignored _ -> (None, [])

let compile (type context output) meth ?group ?tags ?policy ?description
    ?(deprecated = false) ?summary ~operation_id ~auth
    ~(response : output Response.success) (operation : (context, output) operation) =
  let open Lwt.Syntax in
  let tags = Group.Internal.tags group tags in
  let policy = Group.Internal.policy group policy in
  let respond_error = Error_policy.respond_error policy in
  let finish request computation =
    let* result = computation in
    match result with
    | Ok output -> Response.Internal.render response output
    | Error error -> respond_error request error
  in
  (* Authentication runs first, then path and query decoding; the first failure is
     answered and the handler never runs. *)
  let prepare route decoder handler request =
    let+ context = Authentication.resolve auth request in
    Result.bind context (fun context ->
        decode_inputs route decoder handler request
        |> Result.map (fun (applied, decoded) -> (context, applied, decoded)))
  in
  let path, parameters, request_body, request_errors, handler =
    match operation with
    | Without_body (decoder, route, handler) ->
        ( Route.pattern route,
          Route.parameters route @ Request_decoder.parameters decoder,
          None,
          [],
          fun request ->
            let* prepared = prepare route decoder handler request in
            match prepared with
            | Error error -> respond_error request error
            | Ok (context, applied, decoded) -> finish request (applied context decoded)
        )
    | With_body (decoder, body, max_bytes, route, handler) -> (
        let request_body, request_errors = document_body body ~policy in
        ( Route.pattern route,
          Route.parameters route @ Request_decoder.parameters decoder,
          request_body,
          request_errors,
          fun request ->
            let* prepared = prepare route decoder handler request in
            match prepared with
            | Error error -> respond_error request error
            | Ok (context, applied, decoded) -> (
                let* input = read_body body max_bytes request in
                match input with
                | Error (`Request error) ->
                    Error_policy.respond_request_error policy request error
                | Error (`App error) -> respond_error request error
                | Ok input -> finish request (applied context input decoded)) ))
  in
  check_unique_parameters ~operation_id parameters;
  let security = Authentication.security auth in
  (* A public endpoint never authenticates, so it cannot answer 401, and it has no
     principal to refuse, so it cannot answer 403. Documenting them anyway would tell
     clients to handle states the endpoint cannot produce. *)
  let error_responses =
    match security with
    | No_security ->
        List.filter
          (fun (response : Response.t) ->
            not (List.mem response.status [ "401"; "403" ]))
          (Error_policy.error_responses policy)
    | Required_token _ | Optional_token _ -> Error_policy.error_responses policy
  in
  let responses = Response.Internal.document response :: error_responses in
  let undocumented (candidate : Response.t) =
    not
      (List.exists
         (fun (response : Response.t) -> response.status = candidate.status)
         responses)
  in
  let contract : Api_contract.operation =
    {
      meth;
      path;
      tags;
      summary = Option.value summary ~default:(humanize_operation_id operation_id);
      description;
      operation_id;
      deprecated;
      parameters;
      request_body;
      responses = responses @ List.filter undocumented request_errors;
      security;
    }
  in
  (* Exceptions escaping a handler never reach Dream's default error page. They are
     rendered by the endpoint's own error responder as an unexpected infrastructure
     failure labelled with the operation id. Lwt cancellation is propagated unchanged. *)
  let guarded =
    Error_policy.guard policy ~component:"handler" ~operation:operation_id handler
  in
  {
    contract;
    handler =
      (fun request ->
        Endpoint_operation.set request ~operation_id ~route:path;
        guarded request);
  }

let without_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ?(request = Request_decoder.no_input) ?summary ~operation_id ~response route handler
    =
  compile meth ?group ?tags ?policy ?description ?deprecated ?summary ~operation_id
    ~auth ~response
    (Without_body (request, route, handler))

let with_body meth ?group ?tags ?policy ?description ?deprecated ~auth
    ?(request = Request_decoder.no_input) ?max_body_bytes ?summary ~operation_id ~body
    ~response route handler =
  compile meth ?group ?tags ?policy ?description ?deprecated ?summary ~operation_id
    ~auth ~response
    (With_body (request, body, max_body_bytes, route, handler))

(* Each builder is eta-expanded: a partial application of [without_body] or [with_body]
   would be weakly polymorphic, fixing its handler type at the first use. *)
let get ?group ?tags ?policy ?description ?deprecated ~auth ?request ?summary
    ~operation_id ~response route handler =
  without_body `GET ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?summary ~operation_id ~response route handler

let delete ?group ?tags ?policy ?description ?deprecated ~auth ?request ?summary
    ~operation_id ~response route handler =
  without_body `DELETE ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?summary ~operation_id ~response route handler

let post ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
    ?summary ~operation_id ~body ~response route handler =
  with_body `POST ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route handler

let put ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
    ?summary ~operation_id ~body ~response route handler =
  with_body `PUT ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route handler

let patch ?group ?tags ?policy ?description ?deprecated ~auth ?request ?max_body_bytes
    ?summary ~operation_id ~body ~response route handler =
  with_body `PATCH ?group ?tags ?policy ?description ?deprecated ~auth ?request
    ?max_body_bytes ?summary ~operation_id ~body ~response route handler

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

type cors = {
  allow_methods : string list;
  allow_headers : string list;
  expose_headers : string list;
  allow_credentials : bool;
  max_age_seconds : int;
}

type settings = {
  interface : string;
  port : int;
  cors_allow_origin : string;
  cors : cors;
  max_json_body_bytes : int;
  shutdown_timeout_seconds : float;
}

let default_allow_methods =
  [ "GET"; "HEAD"; "POST"; "PUT"; "PATCH"; "DELETE"; "OPTIONS" ]

let default_allow_headers =
  [ "Accept"; "Authorization"; "Content-Type"; "X-Request-Id" ]

let default_expose_headers = [ "X-Request-Id" ]
let default_allow_credentials = true
let default_max_age_seconds = 86400

let default_cors =
  {
    allow_methods = default_allow_methods;
    allow_headers = default_allow_headers;
    expose_headers = default_expose_headers;
    allow_credentials = default_allow_credentials;
    max_age_seconds = default_max_age_seconds;
  }

let cors ?(allow_methods = default_allow_methods)
    ?(allow_headers = default_allow_headers) ?(expose_headers = default_expose_headers)
    ?(allow_credentials = default_allow_credentials)
    ?(max_age_seconds = default_max_age_seconds) () =
  { allow_methods; allow_headers; expose_headers; allow_credentials; max_age_seconds }

let settings =
  let open Env_config.Syntax in
  let+ interface = Env_config.string "INTERFACE" ~default:"0.0.0.0"
  and+ port = Env_config.variable "PORT" ~default:"8080" Env_config.Parse.port
  and+ cors_allow_origin = Env_config.string "CORS_ALLOW_ORIGIN" ~default:"*"
  and+ allow_methods =
    Env_config.variable "CORS_ALLOW_METHODS"
      ~default:(String.concat "," default_allow_methods)
      Env_config.Parse.comma_separated
  and+ allow_headers =
    Env_config.variable "CORS_ALLOW_HEADERS"
      ~default:(String.concat "," default_allow_headers)
      Env_config.Parse.comma_separated
  and+ expose_headers =
    Env_config.variable "CORS_EXPOSE_HEADERS"
      ~default:(String.concat "," default_expose_headers)
      Env_config.Parse.comma_separated
  and+ allow_credentials =
    Env_config.variable "CORS_ALLOW_CREDENTIALS"
      ~default:(string_of_bool default_allow_credentials)
      Env_config.Parse.bool
  and+ max_age_seconds =
    Env_config.variable "CORS_MAX_AGE_SECONDS"
      ~default:(string_of_int default_max_age_seconds)
      Env_config.Parse.positive_int
  and+ max_json_body_bytes =
    Env_config.variable "MAX_JSON_BODY_BYTES"
      ~default:(string_of_int Request_body.default_max_json_body_bytes)
      Env_config.Parse.positive_int
  and+ shutdown_timeout_seconds =
    Env_config.variable "SHUTDOWN_TIMEOUT_SECONDS" ~default:"30"
      Env_config.Parse.positive_float
  in
  {
    interface;
    port;
    cors_allow_origin;
    cors =
      cors ~allow_methods ~allow_headers ~expose_headers ~allow_credentials
        ~max_age_seconds ();
    max_json_body_bytes;
    shutdown_timeout_seconds;
  }

open Lwt.Syntax

let split_origins value =
  value |> String.split_on_char ',' |> List.map String.trim
  |> List.filter (fun origin -> not (String.equal origin ""))

(* A response that depends on the origin must say so, or a shared cache may serve one
   origin's answer to another. A configured allow-list is echoed back per request so an
   allowed origin can carry credentials and read the correlation header; the wildcard
   form can do neither, so credentials are dropped to keep the response valid. *)
let cors_middleware ~allow_origin ~(cors : cors) inner request =
  let* response = inner request in
  let allowed = split_origins allow_origin in
  let wildcard = List.mem "*" allowed in
  let selected =
    if wildcard then "*"
    else
      match Dream.header request "Origin" with
      | Some origin when List.mem origin allowed -> origin
      | _ -> ( match allowed with origin :: _ -> origin | [] -> allow_origin)
  in
  let credentials = cors.allow_credentials && not wildcard in
  let headers =
    [
      ("Access-Control-Allow-Origin", selected);
      ("Access-Control-Allow-Headers", String.concat ", " cors.allow_headers);
      ("Access-Control-Allow-Methods", String.concat ", " cors.allow_methods);
      ("Access-Control-Expose-Headers", String.concat ", " cors.expose_headers);
    ]
    @ (if credentials then [ ("Access-Control-Allow-Credentials", "true") ] else [])
    @ (if wildcard then [] else [ ("Vary", "Origin") ])
    @
    match Dream.method_ request with
    | `OPTIONS -> [ ("Access-Control-Max-Age", string_of_int cors.max_age_seconds) ]
    | _ -> []
  in
  List.iter (fun (name, value) -> Dream.add_header response name value) headers;
  Lwt.return response

let preflight _request = Dream.empty `No_Content

(* HEAD is routed to the GET handler of the same path; the body is discarded here so
   every HEAD response, including the 404 and 405 fallbacks, keeps GET's status and
   headers but carries no body. *)
let strip_head_body inner request =
  if Dream.method_ request = `HEAD then (
    let* response = inner request in
    Dream.set_body response "";
    Lwt.return response)
  else inner request

let http_methods : Api_contract.http_method list =
  [ `GET; `POST; `PUT; `PATCH; `DELETE ]

let method_name : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

let register_method method_ pattern handler =
  match method_ with
  | `GET -> Dream.get pattern handler
  | `POST -> Dream.post pattern handler
  | `PUT -> Dream.put pattern handler
  | `PATCH -> Dream.patch pattern handler
  | `DELETE -> Dream.delete pattern handler

(* Group every endpoint's contract by path so a request to a known path with an
   unsupported method can answer 405 and list the methods that are available, instead of
   falling through to Dream's empty 404. *)
let paths_with_methods endpoints =
  List.fold_left
    (fun paths (endpoint : Endpoint.t) ->
      let operation = Endpoint.contract endpoint in
      let methods = Option.value ~default:[] (List.assoc_opt operation.path paths) in
      if List.mem operation.meth methods then paths
      else
        (operation.path, operation.meth :: methods)
        :: List.remove_assoc operation.path paths)
    [] endpoints

let method_not_allowed ~error_responder names request =
  let* response = error_responder request (App_error.Method_not_allowed names) in
  Dream.add_header response "Allow" (String.concat ", " names);
  Lwt.return response

(* [HEAD] is available wherever [GET] is, so [Allow] names it there. *)
let allowed_names used =
  List.concat_map
    (fun method_ ->
      if List.mem method_ used then
        method_name method_ :: (if method_ = `GET then [ "HEAD" ] else [])
      else [])
    http_methods

let method_not_allowed_routes ~error_responder endpoints =
  paths_with_methods endpoints
  |> List.concat_map (fun (path, used) ->
      let names = allowed_names used in
      let reject request = method_not_allowed ~error_responder names request in
      List.filter_map
        (fun method_ ->
          if List.mem method_ used then None
          else Some (register_method method_ path reject))
        http_methods
      @ if List.mem `GET used then [] else [ Dream.head path reject ])

(* HEAD reuses the compiled GET handler of the same path; [strip_head_body] removes the
   body, so this only has to make Dream match the request. *)
let head_routes endpoints =
  List.filter_map
    (fun endpoint ->
      let operation = Endpoint.contract endpoint in
      if operation.meth = `GET then
        Some (Dream.head operation.path (Endpoint.handler endpoint))
      else None)
    endpoints

let route_not_found ~error_responder request =
  error_responder request (App_error.Not_found "route")

(* Application middleware wraps the router, inside the framework's body limit, exception
   boundary, logging, and correlation stack, so it sees a correlated request, its
   exceptions are rendered by the server's error responder, and it can still
   short-circuit before routing. The first entry is the outermost. *)
let apply_middleware middleware handler =
  List.fold_right (fun middleware handler -> middleware handler) middleware handler

let handler ?(logger = true) ?(error_responder = Error_policy.respond_error)
    ?(middleware = []) ~title ?version ?servers settings ~shutdown endpoints =
  let log = if logger then Dream.logger else Fun.id in
  let routes =
    (Dream.options "/**" preflight :: Api_docs.routes ~title ?version ?servers endpoints)
    @ Endpoint.dream_routes endpoints
    @ head_routes endpoints
    @ method_not_allowed_routes ~error_responder endpoints
    @ [ Dream.any "/**" (route_not_found ~error_responder) ]
  in
  (* CORS and the HEAD body-stripper sit outside the logging and exception middleware so
     their effect reaches every response. Request logging wraps the exception boundary,
     so a rendered failure is logged with its final status. [Request_id] sits outermost
     so every response, including a 404 or a rendered failure, carries the correlation
     id. *)
  Server_shutdown.middleware shutdown
  @@ Request_id.correlate
  @@ cors_middleware ~allow_origin:settings.cors_allow_origin ~cors:settings.cors
  @@ strip_head_body @@ log
  @@ Error_policy.guard ~respond:error_responder ~component:"server"
       ~operation:"middleware"
  @@ Request_body.limit_json_body ~max_bytes:settings.max_json_body_bytes
  @@ apply_middleware middleware @@ Dream.router routes

let serve settings ~shutdown ~stop handler =
  Lwt.finalize
    (fun () ->
      Dream.serve ~interface:settings.interface ~port:settings.port ~stop handler)
    (fun () ->
      Server_shutdown.begin_shutdown shutdown;
      let open Lwt.Syntax in
      let+ outcome =
        Server_shutdown.await_drained_within ~timeout:settings.shutdown_timeout_seconds
          shutdown
      in
      match outcome with
      | `Drained -> ()
      | `Timed_out ->
          Dream.warning (fun log ->
              log "shutdown timed out after %.0fs with %d requests still active"
                settings.shutdown_timeout_seconds
                (Server_shutdown.active_requests shutdown)))

(* The first SIGINT or SIGTERM resolves [stop]; later ones are ignored so a repeated
   Ctrl-C does not interrupt the drain. Handlers are removed once serving ends. *)
let stop_on_signals serve =
  let stop, signal_stop = Lwt.wait () in
  let stop_requested = ref false in
  let request_stop _signal =
    if not !stop_requested then begin
      stop_requested := true;
      Lwt.wakeup_later signal_stop ()
    end
  in
  let handlers =
    [
      Lwt_unix.on_signal Sys.sigint request_stop;
      Lwt_unix.on_signal Sys.sigterm request_stop;
    ]
  in
  Lwt.finalize
    (fun () -> serve stop)
    (fun () ->
      List.iter Lwt_unix.disable_signal_handler handlers;
      Lwt.return_unit)

let run ?logger ?error_responder ?middleware ~title ?version ?servers settings endpoints
    =
  let shutdown = Server_shutdown.create () in
  let handler =
    handler ?logger ?error_responder ?middleware ~title ?version ?servers settings
      ~shutdown endpoints
  in
  stop_on_signals (fun stop -> serve settings ~shutdown ~stop handler)

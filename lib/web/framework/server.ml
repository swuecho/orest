type cors = Cors.t
type settings = Server_settings.t

let default_cors = Cors.default
let cors = Cors.make

open Lwt.Syntax

(* HEAD is routed to the GET handler of the same path; the body is discarded here so
   every HEAD response, including the 404 and 405 fallbacks, keeps GET's status and
   headers but carries no body. *)
let strip_head_body inner request =
  if Dream.method_ request = `HEAD then (
    let* response = inner request in
    Dream.set_body response "";
    Lwt.return response)
  else inner request

(* Application middleware wraps the router, inside the framework's body limit, exception
   boundary, logging, and correlation stack, so it sees a correlated request, its
   exceptions are rendered by the server's error responder, and it can still
   short-circuit before routing. The first entry is the outermost. *)
let apply_middleware middleware handler =
  List.fold_right (fun middleware handler -> middleware handler) middleware handler

let handler ?(logger = true) ?error_responder ?(policy = Endpoint.policy ())
    ?(middleware = []) ?(telemetry = App_telemetry.noop) ~title ?version ?servers
    ?(routes = []) ?(docs = true) (settings : Server_settings.t) ~shutdown endpoints =
  (* The endpoint policy is the single source for how application errors render. Its
     responder is the default for the router-level fallbacks, so a request answered
     with 404 or 405 uses the same body and status mapping as a handler error. Passing
     [error_responder] still overrides it. *)
  let error_responder =
    match error_responder with
    | Some responder -> responder
    | None -> Endpoint.policy_respond_error policy
  in
  let log = if logger then Request_log.middleware else Fun.id in
  let documentation =
    if docs then Api_docs.routes ~title ?version ?servers endpoints else []
  in
  let all_routes =
    (Dream.options "/**" Cors.preflight :: documentation)
    @ Endpoint.dream_routes endpoints
    @ routes
    @ Router.fallback_routes ~error_responder endpoints
  in
  (* CORS and the HEAD body-stripper sit outside the logging and exception middleware so
     their effect reaches every response. Request logging wraps the exception boundary,
     so a rendered failure is logged with its final status. [Request_id] sits outermost
     so every response, including a 404 or a rendered failure, carries the correlation
     id. *)
  Server_shutdown.middleware shutdown
  @@ Request_id.correlate
  @@ Request_telemetry.middleware ~telemetry
  @@ Cors.middleware ~allow_origin:settings.cors_allow_origin ~cors:settings.cors
  @@ Security_headers.middleware settings.security_headers
  @@ strip_head_body @@ log
  @@ Request_deadline.middleware ~respond:error_responder
       ~request_timeout_seconds:settings.request_timeout_seconds
  @@ Error_policy.guard ~respond:error_responder ~component:"server"
       ~operation:"middleware"
  @@ Request_body.limit_json_body ~max_bytes:settings.max_json_body_bytes
  @@ apply_middleware middleware @@ Dream.router all_routes

let serve (settings : Server_settings.t) ~shutdown ~stop handler =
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

let run ?logger ?error_responder ?policy ?middleware ?telemetry ~title ?version ?servers
    ?routes ?docs settings endpoints =
  let shutdown = Server_shutdown.create () in
  let handler =
    handler ?logger ?error_responder ?policy ?middleware ?telemetry ~title ?version
      ?servers ?routes ?docs settings ~shutdown endpoints
  in
  Signals.with_stop (fun stop -> serve settings ~shutdown ~stop handler)

open Lwt.Syntax

let log_src = Logs.Src.create "orest.server"

let ensure_logs_reporter () =
  if Logs.reporter () == Logs.nop_reporter then (
    Logs.set_reporter (Logs_fmt.reporter ());
    if Option.is_none (Logs.level ()) then Logs.set_level (Some Logs.Info))

(* HEAD is routed to the GET handler of the same path; the body is discarded here so
   every HEAD response, including the 404 and 405 fallbacks, keeps GET's status and
   headers but carries no body. *)
let strip_head_body inner request =
  if Http.meth request = `HEAD then
    let+ response = inner request in
    Http.set_body response ""
  else inner request

(* Application middleware wraps the router, inside the framework's body limit, exception
   boundary, logging, and correlation stack, so it sees a correlated request, its
   exceptions are rendered by the server's error responder, and it can still
   short-circuit before routing. The first entry is the outermost. *)
let apply_middleware middleware handler =
  List.fold_right (fun middleware handler -> middleware handler) middleware handler

(* The server's defaults, carried on each request for the endpoint to read. *)
let with_body_limit max_bytes inner request =
  inner (Http.with_body_limit request max_bytes)

let with_idempotency store inner request = inner (Http.with_idempotency request store)

let handler ?(logger = true) ?(policy = Error_policy.make ()) ?(middleware = [])
    ?(telemetry = App_telemetry.noop) ?(etag = true) ?(compression = true)
    ?(idempotency = Idempotency.memory ()) ~title ?version ?servers ?(routes = [])
    ?(docs = true) (settings : Server_settings.t) ~shutdown endpoints =
  (* The endpoint policy is the single source for how application errors render. Its
     responder also renders the router-level fallbacks, so a request answered with 404
     or 405 uses the same body and status mapping as a handler error. *)
  let error_responder request error =
    Lwt.return (Error_policy.respond_error policy request error)
  in
  let log = if logger then Request_log.middleware else Fun.id in
  let compress =
    if compression then Compression.middleware ?min_bytes:None else Fun.id
  in
  let conditional = if etag then Conditional_get.middleware else Fun.id in
  let documentation =
    if docs then Api_docs.routes ~title ?version ?servers endpoints else []
  in
  let all_routes =
    (Router.options "/**" Cors.preflight :: documentation)
    @ Router.routes endpoints @ routes
  in
  let not_found request = error_responder request (App_error.Not_found "route") in
  let method_not_allowed names request =
    let+ response = error_responder request (App_error.Method_not_allowed names) in
    Http.add_header response "Allow" (String.concat ", " names)
  in
  (* CORS and the HEAD body-stripper sit outside the logging and exception middleware so
     their effect reaches every response. Request logging wraps the exception boundary,
     so a rendered failure is logged with its final status. [Request_id] sits outermost
     so every response, including a 404 or a rendered failure, carries the correlation
     id. Compression wraps the conditional GET, so a tag is computed from the
     uncompressed body and a 304 is never compressed; the log records the final status.
  *)
  Server_shutdown.middleware shutdown
  @@ Request_id.correlate
  @@ Request_telemetry.middleware ~telemetry
  @@ Cors.middleware ~allow_origin:settings.cors_allow_origin ~cors:settings.cors
  @@ Security_headers.middleware settings.security_headers
  @@ strip_head_body @@ log @@ compress @@ conditional
  @@ Request_deadline.middleware ~respond:error_responder
       ~request_timeout_seconds:settings.request_timeout_seconds
  @@ Error_policy.guard policy ~component:"server" ~operation:"middleware"
  @@ with_body_limit settings.max_json_body_bytes
  @@ with_idempotency idempotency @@ apply_middleware middleware
  @@ Router.router ~not_found ~method_not_allowed ~head_falls_back_to_get:true
       all_routes

let wire_handler (handler : Http.handler) (req : Orest_http_cohttp.request) =
  let http_req =
    Http.request
      ~meth:(Http.string_to_method req.meth)
      ~target:req.target ?client:req.client ~headers:req.headers ~query:req.query
      ~body:{ Http.read = req.body.read; close = req.body.close }
      ()
  in
  let+ resp = handler http_req in
  {
    Orest_http_cohttp.status = Http.status_to_int resp.status;
    headers = resp.headers;
    body = resp.body;
    stream = resp.stream;
  }

let serve ?(reuse_port = false) (settings : Server_settings.t) ~shutdown ~stop handler =
  ensure_logs_reporter ();
  Lwt.finalize
    (fun () ->
      Orest_http_cohttp.serve ~reuse_port ~interface:settings.interface
        ~port:settings.port ~stop (wire_handler handler))
    (fun () ->
      Server_shutdown.begin_shutdown shutdown;
      let+ outcome =
        Server_shutdown.await_drained_within ~timeout:settings.shutdown_timeout_seconds
          shutdown
      in
      match outcome with
      | `Drained -> ()
      | `Timed_out ->
          Logs.warn ~src:log_src (fun log ->
              log "shutdown timed out after %.0fs with %d requests still active"
                settings.shutdown_timeout_seconds
                (Server_shutdown.active_requests shutdown)))

let run ?logger ?policy ?middleware ?telemetry ?etag ?compression ?idempotency
    ?reuse_port ~title ?version ?servers ?routes ?docs settings endpoints =
  let shutdown = Server_shutdown.create () in
  let handler =
    handler ?logger ?policy ?middleware ?telemetry ?etag ?compression ?idempotency
      ~title ?version ?servers ?routes ?docs settings ~shutdown endpoints
  in
  Signals.with_stop (fun stop -> serve ?reuse_port settings ~shutdown ~stop handler)

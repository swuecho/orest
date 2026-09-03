type settings = {
  interface : string;
  port : int;
  cors_allow_origin : string;
  max_json_body_bytes : int;
  shutdown_timeout_seconds : float;
}

let settings =
  let open Env_config.Syntax in
  let+ interface = Env_config.string "INTERFACE" ~default:"0.0.0.0"
  and+ port = Env_config.variable "PORT" ~default:"8080" Env_config.Parse.port
  and+ cors_allow_origin = Env_config.string "CORS_ALLOW_ORIGIN" ~default:"*"
  and+ max_json_body_bytes =
    Env_config.variable "MAX_JSON_BODY_BYTES"
      ~default:(string_of_int Request_body.default_max_json_body_bytes)
      Env_config.Parse.positive_int
  and+ shutdown_timeout_seconds =
    Env_config.variable "SHUTDOWN_TIMEOUT_SECONDS" ~default:"30"
      Env_config.Parse.positive_float
  in
  { interface; port; cors_allow_origin; max_json_body_bytes; shutdown_timeout_seconds }

open Lwt.Syntax

(* A response that depends on the origin must say so, or a shared cache may serve one
   origin's answer to another. *)
let cors ~allow_origin inner request =
  let* response = inner request in
  ([
     ("Access-Control-Allow-Origin", allow_origin);
     ("Access-Control-Allow-Headers", "Accept, Authorization, Content-Type");
     ("Access-Control-Allow-Methods", "GET, HEAD, POST, DELETE, OPTIONS, PUT, PATCH");
   ]
  @ if String.equal allow_origin "*" then [] else [ ("Vary", "Origin") ])
  |> List.iter (fun (name, value) -> Dream.add_header response name value);
  Lwt.return response

let preflight _request = Dream.empty `No_Content

let handler ?(logger = true) ~title settings ~shutdown endpoints =
  let log = if logger then Dream.logger else Fun.id in
  Server_shutdown.middleware shutdown
  @@ Request_id.correlate @@ log
  @@ cors ~allow_origin:settings.cors_allow_origin
  @@ Request_body.limit_json_body ~max_bytes:settings.max_json_body_bytes
  @@ Dream.router
       ((Dream.options "/**" preflight :: Api_docs.routes ~title endpoints)
       @ Endpoint.dream_routes endpoints)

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

let run ?logger ~title settings endpoints =
  let shutdown = Server_shutdown.create () in
  let handler = handler ?logger ~title settings ~shutdown endpoints in
  stop_on_signals (fun stop -> serve settings ~shutdown ~stop handler)

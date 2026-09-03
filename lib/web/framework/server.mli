(** Process-level HTTP serving shared by every API built on the framework: the standard
    middleware stack, the listening socket, and drained shutdown. *)

type settings = {
  interface : string;
  port : int;
  cors_allow_origin : string;
  max_json_body_bytes : int;
  shutdown_timeout_seconds : float;  (** Longest wait for in-flight requests. *)
}

val settings : settings Env_config.t
(** [INTERFACE] (default [0.0.0.0]), [PORT] (8080), [CORS_ALLOW_ORIGIN] ([*]),
    [MAX_JSON_BODY_BYTES] (1 MiB), and [SHUTDOWN_TIMEOUT_SECONDS] (30). *)

val handler :
  ?logger:bool ->
  title:string ->
  settings ->
  shutdown:Server_shutdown.t ->
  Endpoint.t list ->
  Dream.handler
(** The complete handler for an endpoint list: shutdown tracking, request correlation
    via [X-Request-Id], request logging (unless [logger] is [false]), CORS with OPTIONS
    preflight, the configured JSON body limit, the API documentation routes under
    [title], and every endpoint. Raises [Invalid_argument] on duplicate routes or
    operation ids, as {!Endpoint.dream_routes} does. *)

val serve :
  settings ->
  shutdown:Server_shutdown.t ->
  stop:unit Lwt.t ->
  Dream.handler ->
  unit Lwt.t
(** Serves [handler] until [stop] resolves, then waits up to [shutdown_timeout_seconds]
    for requests tracked by [shutdown] to finish, logging a warning if some are still
    active. *)

val run : ?logger:bool -> title:string -> settings -> Endpoint.t list -> unit Lwt.t
(** [handler] and [serve] together, stopping on the first [SIGINT] or [SIGTERM]. *)

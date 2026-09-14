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
    [MAX_JSON_BODY_BYTES] (1 MiB), and [SHUTDOWN_TIMEOUT_SECONDS] (30).
    [CORS_ALLOW_ORIGIN] may be [*] or a comma-separated allow-list of origins. *)

val handler :
  ?logger:bool ->
  ?error_responder:(Dream.request -> App_error.t -> Dream.response Lwt.t) ->
  title:string ->
  ?version:string ->
  ?servers:string list ->
  settings ->
  shutdown:Server_shutdown.t ->
  Endpoint.t list ->
  Dream.handler
(** The complete handler for an endpoint list: shutdown tracking, request correlation
    via [X-Request-Id], request logging (unless [logger] is [false]), CORS with OPTIONS
    preflight, the configured JSON body limit, the API documentation routes under
    [title], and every endpoint. Raises [Invalid_argument] on duplicate routes or
    operation ids, as {!Endpoint.dream_routes} does.

    A path that matches no endpoint answers [404], and a path requested with an
    unsupported method answers [405] with an [Allow] header, both rendered as JSON by
    [error_responder] (default {!Error_policy.respond_error}). [HEAD] is served from the
    matching [GET] endpoint without a body (or answered as [404]/[405] otherwise). An
    exception escaping any middleware or handler is caught by the top-level boundary and
    rendered as an unexpected infrastructure failure; {!Error_policy.guard} documents
    the behaviour. Pass a custom [error_responder] to keep an application's error body
    for these framework-level answers. [version] and [servers] are rendered into the
    OpenAPI document served at [/openapi.json] (defaults: ["1.0.0"] and no servers), so
    an application can keep the served and exported documents identical. *)

val serve :
  settings ->
  shutdown:Server_shutdown.t ->
  stop:unit Lwt.t ->
  Dream.handler ->
  unit Lwt.t
(** Serves [handler] until [stop] resolves, then waits up to [shutdown_timeout_seconds]
    for requests tracked by [shutdown] to finish, logging a warning if some are still
    active. *)

val run :
  ?logger:bool ->
  ?error_responder:(Dream.request -> App_error.t -> Dream.response Lwt.t) ->
  title:string ->
  ?version:string ->
  ?servers:string list ->
  settings ->
  Endpoint.t list ->
  unit Lwt.t
(** [handler] and [serve] together, stopping on the first [SIGINT] or [SIGTERM]. *)

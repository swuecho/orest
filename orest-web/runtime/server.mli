(** Process-level HTTP serving shared by every API built on the framework: the standard
    middleware stack, the listening socket, and drained shutdown. *)

type cors = Cors.t
(** Cross-origin policy beyond the allowed origins. [allow_headers] must list every
    request header a browser may send, and [expose_headers] every response header it may
    read; both default to the framework's own headers. Wildcard origins drop credentials
    so the response stays valid. Build one with {!val:cors}. *)

val default_cors : cors

val cors :
  ?allow_methods:string list ->
  ?allow_headers:string list ->
  ?expose_headers:string list ->
  ?allow_credentials:bool ->
  ?max_age_seconds:int ->
  unit ->
  cors
(** [cors ()] builds a policy, defaulting each field. *)

type settings = Server_settings.t

val handler :
  ?logger:bool ->
  ?error_responder:(Dream.request -> App_error.t -> Dream.response Lwt.t) ->
  ?policy:Policy.t ->
  ?middleware:(Dream.handler -> Dream.handler) list ->
  ?telemetry:App_telemetry.t ->
  title:string ->
  ?version:string ->
  ?servers:string list ->
  ?routes:Dream.route list ->
  ?docs:bool ->
  settings ->
  shutdown:Server_shutdown.t ->
  Endpoint.t list ->
  Dream.handler
(** The complete handler for an endpoint list: shutdown tracking, request correlation
    via [X-Request-Id], request logging (unless [logger] is [false]), CORS with OPTIONS
    preflight, the configured JSON body limit, the API documentation routes under
    [title], and every endpoint. Raises [Invalid_argument] on duplicate routes or
    operation ids, as {!Orest_web.Endpoint.dream_routes} does.

    [policy] is the endpoint error policy (default {!val:Orest_web.Policy.make}). Its
    responder renders the router-level fallbacks — [404], [405], and any exception
    escaping middleware or routing — so the whole stack shares one error body and status
    mapping. Passing [error_responder] overrides that responder. [middleware] is applied
    around the router, inside the body limit, request correlation, logging, and
    exception boundary, so each entry sees the request id and has its exceptions
    rendered by the same responder. The first entry is outermost.

    [routes] are extra Dream routes mounted after the typed endpoints and before the
    fallbacks, for static assets, redirects, or probes that are not part of the typed
    contract. [docs] (default [true]) mounts [/openapi.json] and [/docs]; pass
    [docs:false] to leave those paths to [routes] or the fallbacks.

    [telemetry] (default {!App_kernel.App_telemetry.noop}) receives one [Server] span
    per request, named by the matched endpoint's operation id when one matched, with the
    method, path, response status, and duration. It is installed before routing, so a
    database or client call made inside the handler records against it too.

    A path that matches no endpoint answers [404], and a path requested with an
    unsupported method answers [405] with an [Allow] header, both rendered by the
    policy. [HEAD] is served from the matching [GET] endpoint without a body (or
    answered as [404]/[405] otherwise). An exception escaping any middleware or handler
    is caught by the top-level boundary and rendered as an unexpected infrastructure
    failure; {!Orest_web.Error_policy.guard} documents the behaviour. [version] and
    [servers] are rendered into the OpenAPI document served at [/openapi.json]
    (defaults: ["1.0.0"] and no servers), so an application can keep the served and
    exported documents identical. *)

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
  ?policy:Policy.t ->
  ?middleware:(Dream.handler -> Dream.handler) list ->
  ?telemetry:App_telemetry.t ->
  title:string ->
  ?version:string ->
  ?servers:string list ->
  ?routes:Dream.route list ->
  ?docs:bool ->
  settings ->
  Endpoint.t list ->
  unit Lwt.t
(** [handler] and [serve] together, stopping on the first [SIGINT] or [SIGTERM]. *)

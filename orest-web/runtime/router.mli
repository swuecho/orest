(** HTTP path routing and endpoint dispatch over {!Orest_web.Http}.

    Replaces Dream's router and adapter layer with a flat segment router supporting
    literal segments, [:param] captures (percent-decoded into
    {!Orest_web.Http.path_param}), and trailing [/**] wildcards. Also provides the
    in-process {!Api_client.transport} and runtime middleware helpers for error
    rendering, exception guarding, body limits, and idempotency stores. *)

type route

val get : string -> Http.handler -> route
val post : string -> Http.handler -> route
val put : string -> Http.handler -> route
val patch : string -> Http.handler -> route
val delete : string -> Http.handler -> route
val head : string -> Http.handler -> route
val options : string -> Http.handler -> route
val any : string -> Http.handler -> route

val router : ?not_found:Http.handler -> route list -> Http.handler
(** Dispatches a request to the first matching route in order, populating matched
    [:param] captures on the request. Unmatched requests invoke [not_found] (default
    empty [404 Not Found]). *)

val handler : Endpoint.t -> Http.handler
(** Wraps one compiled endpoint so it records {!Endpoint_operation} before running
    {!Orest_web.Endpoint.handle}. *)

val routes : Endpoint.t list -> route list
(** Compiles a list of endpoints into routes after verifying uniqueness with
    {!Orest_web.Endpoint.check_unique}. *)

val fallback_routes :
  error_responder:(Http.request -> App_error.t -> Http.response Lwt.t) ->
  Endpoint.t list ->
  route list
(** [HEAD] routes mirroring [GET] endpoints, [405 Method Not Allowed] routes with an
    [Allow] header for known paths requested with unsupported methods, and a catch-all
    [404 Not Found] route. *)

val respond_error : Error_policy.t -> Http.request -> App_error.t -> Http.response Lwt.t
(** Renders an {!App_kernel.App_error.t} through [policy]. *)

val guard : Error_policy.t -> component:string -> operation:string -> Http.middleware
(** Top-level exception boundary for middleware and routing. *)

val limit_json_body : max_bytes:int -> Http.middleware
(** Attaches the server's default body size limit to each request. *)

val idempotency_store : Idempotency.store -> Http.middleware
(** Attaches the server's idempotency store to each request. *)

val transport : Http.handler -> Api_client.transport
(** In-process {!Api_client.transport} backed directly by an {!Orest_web.Http.handler}.
*)

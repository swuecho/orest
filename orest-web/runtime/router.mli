(** Segment-trie HTTP router and endpoint dispatch over {!Orest_web.Http}.

    Routes are compiled into a path-segment trie supporting literal segments, [:param]
    captures (percent-decoded into {!Orest_web.Http.path_param}), and trailing [/**]
    wildcards, giving [O(path depth)] dispatch with literal > [:param] > [/**] priority.
    Handles [HEAD] fallback to [GET], [405 Method Not Allowed] with [Allow], and [404]
    natively in one traversal without generating synthetic fallback routes.

    Also provides the in-process {!Api_client.transport} and runtime middleware helpers
    for error rendering, exception guarding, body limits, and idempotency stores. *)

type route

val get : string -> Http.handler -> route
val post : string -> Http.handler -> route
val put : string -> Http.handler -> route
val patch : string -> Http.handler -> route
val delete : string -> Http.handler -> route
val head : string -> Http.handler -> route
val options : string -> Http.handler -> route
val any : string -> Http.handler -> route

val static : ?index:string -> ?spa_fallback:string -> root:string -> string -> route
(** Serves static files from [root] under [prefix] (for example, ["/assets"] or ["/"]).
    Rejects path traversal ([..], null bytes) and symlinks escaping [root], sets
    [Content-Type] from the file extension and a strong [ETag] from mtime and size, and
    answers matching [If-None-Match] with [304 Not Modified] without reading the file.
    Directory requests look up [index] (default ["index.html"]); when [spa_fallback] is
    set (for example, [~spa_fallback:"index.html"]), missing files fall back to it. *)

val router :
  ?not_found:Http.handler ->
  ?method_not_allowed:(string list -> Http.handler) ->
  ?head_falls_back_to_get:bool ->
  route list ->
  Http.handler
(** Compiles [routes] into a segment trie and returns a request handler.

    Lookup tries literal segments before [:param] captures and trailing [/**] wildcards.
    When [head_falls_back_to_get] is [true] (default [false]), a [HEAD] request with no
    explicit [HEAD] route dispatches to the matching [GET] route on the same path. When
    no route matches the request's method and path, [method_not_allowed] (if supplied)
    is called with the allowed method names whenever a non-wildcard route matched the
    path; otherwise [not_found] (default empty [404 Not Found]) is called. *)

val handler : Endpoint.t -> Http.handler
(** Wraps one compiled endpoint so it records {!Endpoint_operation} before running
    {!Orest_web.Endpoint.handle}. *)

val routes : Endpoint.t list -> route list
(** Compiles a list of endpoints into routes after verifying uniqueness with
    {!Orest_web.Endpoint.check_unique}. *)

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

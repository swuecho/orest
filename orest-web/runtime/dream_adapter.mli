(** The Dream interpreter for transport-neutral endpoints.

    The core answers an {!type:Orest_web.Http.request} with an
    {!type:Orest_web.Http.response} and depends on no server. This module is the only
    place the two meet: it converts a [Dream.request] (method, target, peer address,
    headers, query, matched path parameters, body stream, the {!Request_id} and the
    configured JSON body limit) into an [Http.request], runs the core, and copies the
    response back, adding each header separately so a repeated [Set-Cookie] stays
    repeated. *)

val routes : Endpoint.t list -> Dream.route list
(** One Dream route per endpoint, at its contract's method and path. Raises
    [Invalid_argument] as {!Orest_web.Endpoint.check_unique} does. *)

val handler : Endpoint.t -> Dream.handler
(** One endpoint's handler, for exercising it without a router. It records the
    endpoint's operation on the request ({!Endpoint_operation}) before running it, so
    request telemetry can name the span. *)

val respond_error :
  Error_policy.t -> Dream.request -> App_error.t -> Dream.response Lwt.t
(** {!Orest_web.Error_policy.respond_error} for a Dream request: the router fallbacks,
    the rate limiter, and the deadline middleware answer through it. *)

val guard :
  Error_policy.t ->
  component:string ->
  operation:string ->
  Dream.handler ->
  Dream.handler
(** {!Orest_web.Error_policy.guard} around a Dream handler: an exception escaping it is
    answered by the policy as an unexpected infrastructure failure, so Dream's default
    error page is never shown. [Lwt.Canceled] propagates unchanged. *)

val limit_json_body : max_bytes:int -> Dream.middleware
(** Records the server's JSON body limit on every request, so it reaches each endpoint
    as {!Orest_web.Http.body_limit} without being threaded through the builders. *)

val streamed : Dream.response -> bool
(** Whether the response's body is a stream ({!Orest_web.Http.val-stream}), written as it is
    produced. Middleware that reads the whole body, such as {!Conditional_get} and
    {!Compression}, leaves a streamed response alone. *)

val idempotency_store : Idempotency.store -> Dream.middleware
(** Hands the server's idempotency-key store to every request, so it reaches each
    endpoint as {!Orest_web.Http.idempotency}. *)

val transport : Dream.handler -> Api_client.transport
(** Runs a client's exchange in-process through a Dream handler, without a socket: the
    transport a test or a same-process consumer gives [Orest_web_client.Client]. *)

(** Implemented endpoints: a {!Spec}, its handler, and the authentication policy.

    {!implement} is the only way to build an endpoint. The spec describes the operation;
    the handler is a plain function whose arguments the spec's route fixes: the route's
    path parameters and query inputs in order, then the authentication context, then the
    validated body ([()] for an operation without one). A route such as
    [Route.(root / "api" / "articles" /: slug /? query)] therefore requires a handler
    [fun slug query actor () -> ...].

    Every endpoint has an exception boundary: an exception escaping the handler is
    rendered by the spec's error policy as an unexpected infrastructure failure, so it
    is logged and answered in the documented error format rather than by a server's
    default error page. Lwt cancellation is propagated unchanged.

    An endpoint is transport-neutral: {!handle} answers an {!type:Http.request}. A
    server interpreter serves a list of them; the Dream one is
    [Orest_web_runtime.Dream_adapter]. *)

type t

val implement :
  ('fn, 'context -> 'h, 'bw, 'b, 'out, 'ow, 'out App_effect.t, 'h, 'c) Spec.t ->
  auth:'context Authentication.policy ->
  'fn ->
  t
(** [implement spec ~auth handler] serves [spec] with [handler], resolving the
    authentication context with [auth]. Raises [Invalid_argument] if [auth] does not
    document exactly the security [spec] declares, which would make the contract lie
    about who may call the operation. *)

(** {2 Endpoints that wait for their dependencies}

    A handler closes over a service and a policy over a way to verify a token, so an
    endpoint built with {!implement} exists only once those do. {!defer} is the same
    pairing with both left as functions. A controller written this way is a list whose
    specs can be read before anything is wired, so the contract and the server are read
    from one list and cannot disagree. *)

type ('auth, 'service) deferred
(** An endpoint awaiting the ['auth] its policy is chosen from and the ['service] its
    handler calls. *)

val defer :
  ('fn, 'context -> 'h, 'bw, 'b, 'out, 'ow, 'out App_effect.t, 'h, 'c) Spec.t ->
  auth:('auth -> 'context Authentication.policy) ->
  ('service -> 'fn) ->
  ('auth, 'service) deferred
(** [defer spec ~auth handler] is [implement spec ~auth:(auth a) (handler s)] once
    {!bind} supplies [a] and [s]. [auth] is [Fun.id] when the controller is handed its
    policy, or a projection such as [fun scheme -> scheme.required]. *)

val defer_with_policy :
  ('fn, 'context -> 'h, 'bw, 'b, 'out, 'ow, 'out App_effect.t, 'h, 'c) Spec.t ->
  ('service -> 'fn) ->
  ('context Authentication.policy, 'service) deferred
(** Shorthand for [defer spec ~auth:Fun.id handler] when a controller receives its
    authentication policy directly. *)

val spec : ('auth, 'service) deferred -> Spec.any
(** The spec, available before {!bind}. *)

val bind : auth:'auth -> 'service -> ('auth, 'service) deferred -> t
(** Completes a deferred endpoint with {!implement}, and raises as it does when the
    policy does not document the spec's security. *)

val contramap :
  auth:('outer_auth -> 'auth) ->
  ('outer_service -> 'service) ->
  ('auth, 'service) deferred ->
  ('outer_auth, 'outer_service) deferred
(** Re-reads a deferred endpoint's dependencies from larger ones, so the controllers of
    one application, each with its own service, form a single list. *)

val contract : t -> Api_contract.operation

val check_unique : t list -> unit
(** Raises [Invalid_argument] if two endpoints share a method and path, or share an
    [operation_id] (see {!Spec.check_unique}). A server interpreter calls it before
    routing a list. *)

val contracts : t list -> Api_contract.operation list
(** Performs the same uniqueness check as {!check_unique}. *)

val handle : t -> Http.request -> Http.response Lwt.t
(** The compiled handler. The request's {!val:Http.path_param}s are the values a router
    matched for the route's parameters. *)

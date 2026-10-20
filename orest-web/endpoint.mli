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
  ('fn, 'context -> 'b -> 'out App_effect.t, 'bw, 'b, 'out, 'ow) Spec.t ->
  auth:'context Authentication.policy ->
  'fn ->
  t
(** [implement spec ~auth handler] serves [spec] with [handler], resolving the
    authentication context with [auth]. Raises [Invalid_argument] if [auth] does not
    document exactly the security [spec] declares, which would make the contract lie
    about who may call the operation. *)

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

(** How an API surface documents and renders errors, shared by every endpoint.

    One constructor, {!make}, covers both the common JSON case ([~error_body] and
    [~request_error_body]) and a surface that answers differently ([~error_responses]
    and [~respond_error]), such as a health probe. *)

type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type t

val make :
  ?registry:Error_policy.registry ->
  ?schema:Yojson.Safe.t ->
  ?error_body:(App_error.t -> Yojson.Safe.t) ->
  ?request_error_body:(Request_error.t -> Yojson.Safe.t) ->
  ?request_error_status:(Request_error.t -> Dream.status) ->
  ?error_responses:Response.t list ->
  ?respond_error:error_responder ->
  unit ->
  t
(** The one error-policy constructor. For the common JSON API, pass [~error_body] and
    [~request_error_body]: the framework derives the catalogues from [schema] (default
    {!Error_policy.error_schema} under [registry]) and the statuses from {!Error_policy}
    and [request_error_status]. A surface that answers differently passes
    [~error_responses] for a restricted catalogue and [~respond_error] for its own
    responder. With none of these, the framework's default JSON body is used. *)

val respond_error : t -> error_responder
(** The responder for application errors. {!Orest_web_runtime.Server.handler} also uses
    it for its router-level fallbacks. *)

val respond_request_error :
  t -> Dream.request -> Request_error.t -> Dream.response Lwt.t
(** The responder for a malformed, oversized, or mistyped request body. *)

val error_responses : t -> Response.t list
(** The documented application-error responses. *)

val request_error_responses : t -> Response.t list
(** The documented request-error responses, for endpoints that read a body. *)

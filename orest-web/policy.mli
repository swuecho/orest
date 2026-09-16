(** How an API surface documents and renders errors, shared by every endpoint.

    One constructor, {!make}, covers both the common JSON case ([~error_body] and
    [~request_error_body]) and a surface that answers differently ([~error_responses] or
    [~respond_error]), such as a health probe. *)

type t

val make :
  ?request_error_status:(Request_error.t -> Dream.status) ->
  ?registry:Error_policy.registry ->
  ?schema:Yojson.Safe.t ->
  ?error_responses:Response.t list ->
  ?request_error_responses:Response.t list ->
  ?respond_error:Endpoint_types.error_responder ->
  ?respond_request_error:Endpoint_types.request_error_responder ->
  ?error_body:(App_error.t -> Yojson.Safe.t) ->
  ?request_error_body:(Request_error.t -> Yojson.Safe.t) ->
  unit ->
  t
(** The one error-policy constructor. For the common JSON API, pass [~error_body] and
    [~request_error_body]: the framework derives the catalogues from [schema] (default
    {!Error_policy.error_schema_for} under [registry]) and renders with
    {!Error_policy.error_responder}. A surface that answers differently passes
    [~error_responses] for a restricted catalogue or [~respond_error] for its own
    responder. With none of these, the framework's default JSON responder is used. *)

val error_responses :
  ?schema:Yojson.Safe.t -> ?registry:Error_policy.registry -> unit -> Response.t list
(** The application-error catalogue. *)

val request_error_responses :
  ?schema:Yojson.Safe.t ->
  ?registry:Error_policy.registry ->
  ?status:(Request_error.t -> Dream.status) ->
  unit ->
  Response.t list
(** The request-error catalogue. *)

val respond_error : t -> Endpoint_types.error_responder
(** The responder [t] uses for application errors. {!Orest_web_runtime.Server.handler} uses it
    for its router-level fallbacks. *)

module Internal : sig
  val default : unit -> t
  val catalogue : t -> Response.t list
  val request_catalogue : t -> Response.t list
  val respond_error : t -> Endpoint_types.error_responder
  val respond_request_error : t -> Endpoint_types.request_error_responder
end

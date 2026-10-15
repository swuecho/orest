(** How an API surface documents and renders errors, shared by every endpoint.

    An error is answered with a JSON body at a status. {!make} takes the body
    ([~error_body], [~request_error_body]) and the status ([~error_status],
    [~request_error_status]) as functions, and documents every response from the same
    functions, so the contract and the server cannot disagree. *)

type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type t

val make :
  ?registry:Error_policy.registry ->
  ?schema:Yojson.Safe.t ->
  ?error_body:(App_error.t -> Yojson.Safe.t) ->
  ?error_status:(App_error.t -> Dream.status) ->
  ?request_error_body:(Request_error.t -> Yojson.Safe.t) ->
  ?request_error_status:(Request_error.t -> Dream.status) ->
  ?error_responses:Response.t list ->
  unit ->
  t
(** Each argument defaults to the framework's choice: the [{"error", "code"}] body of
    {!Error_policy.respond_error}, the statuses of {!Error_policy.status_of_error} under
    [registry], and the {!Error_policy.error_schema} documented for them. [schema] is
    the documented schema of a custom body. [error_responses] replaces the derived
    application-error catalogue, for a surface such as a health probe that documents its
    few answers in its own words. *)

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

(** The HTTP status of every application and request error, the OpenAPI catalogue
    derived from it, and the default way errors are logged and rendered.

    Statuses are a framework decision shared by every API surface; an API chooses only
    how the error body looks, through {!Endpoint.policy}. *)

val unprocessable_entity : Dream.status
val status_of_error : App_error.t -> Dream.status
val status_of_request_error : Request_error.t -> Dream.status

val register : name:string -> status:Dream.status -> description:string -> unit -> unit
(** [register ~name ~status ~description ()] maps an application error created with
    [App_error.application ~name] to the response it produces. Call it during startup,
    before endpoints are built, so the generated OpenAPI document includes the status.
    The same [name] may not be registered with different metadata. An unregistered name
    is answered as an unexpected server error. *)

val registered_errors : unit -> (string * Dream.status * string) list
(** Every registered application error, in name order. *)

val error_catalogue : unit -> (Dream.status * string) list
(** Every distinct status an application error can produce, with its documented
    description, ordered by status code. Derived from the same cases as
    {!status_of_error} plus {!register}, so the two cannot drift. Call it after
    registration. *)

val request_error_catalogue :
  ?status:(Request_error.t -> Dream.status) -> unit -> (Dream.status * string) list
(** The request-error catalogue under [status] (default {!status_of_request_error}). An
    API that reassigns a status passes the function it renders with. *)

val error_schema : Yojson.Safe.t
(** The schema of the default [{"error": string}] body, registered as [ErrorMessage]. *)

val log_error : Dream.request -> App_error.t -> unit
(** Logs infrastructure failures with their component, operation, kind, private
    diagnostic, and the request id when {!Request_id.correlate} is installed. Expected
    application errors are not logged. *)

val error_responder :
  ?status:(App_error.t -> Dream.status) ->
  body:(App_error.t -> Yojson.Safe.t) ->
  Dream.request ->
  App_error.t ->
  Dream.response Lwt.t
(** Logs, then answers with [status] and the JSON [body]. *)

val request_error_responder :
  ?status:(Request_error.t -> Dream.status) ->
  body:(Request_error.t -> Yojson.Safe.t) ->
  Dream.request ->
  Request_error.t ->
  Dream.response Lwt.t

val error_message : App_error.t -> string
val request_error_message : Request_error.t -> string

val respond_error : Dream.request -> App_error.t -> Dream.response Lwt.t
(** The default responder: [{"error": message}] at {!status_of_error}, with a [details]
    array of [{field, message}] objects for validation failures. *)

val respond_request_error : Dream.request -> Request_error.t -> Dream.response Lwt.t

val guard :
  ?respond:(Dream.request -> App_error.t -> Dream.response Lwt.t) ->
  component:string ->
  operation:string ->
  Dream.handler ->
  Dream.handler
(** [guard ~component ~operation handler] catches exceptions escaping [handler] and
    renders them with [respond] (default {!respond_error}) as an unexpected
    infrastructure failure labelled with [component] and [operation]. [Lwt.Canceled]
    propagates unchanged. Endpoints wrap their handlers with this to label failures with
    the operation id; the server wraps the whole route stack with a
    ["server"/"middleware"] label. *)

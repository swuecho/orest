(** The HTTP status of every application and request error, the OpenAPI catalogue
    derived from it, and the default way errors are logged and rendered.

    Statuses are a framework decision shared by every API surface; an API chooses only
    how the error body looks, through {!Endpoint.policy}.

    Application-defined errors are described by an immutable {!registry} value rather
    than process-global state. Two APIs in one process therefore cannot observe each
    other's registrations, and a test needs no process isolation to avoid leaking one.
*)

type registry
(** The set of application-defined error statuses. Build it with {!register}; the empty
    value {!empty_registry} maps every {!App_error.application} to a server error. *)

val empty_registry : registry

val register :
  registry -> name:string -> status:Dream.status -> description:string -> registry
(** [register registry ~name ~status ~description] returns [registry] with [name] mapped
    to the response it produces. Pass the result to {!error_catalogue},
    {!status_of_error}, and {!error_responder} when the policy is built, before
    endpoints are compiled, so the generated OpenAPI document includes the status. The
    same [name] may not be registered with different metadata. An unregistered name is
    answered as an unexpected server error. *)

val registered_errors : registry -> (string * Dream.status * string) list
(** Every registered application error, in name order. *)

val unprocessable_entity : Dream.status
val status_of_error : ?registry:registry -> App_error.t -> Dream.status
val status_of_request_error : Request_error.t -> Dream.status

val error_code : ?registry:registry -> App_error.t -> string
(** The stable [code] rendered in the default error body for an application error. It is
    derived from the error constructor, never from diagnostic text, so a client can
    branch on it. A registered application error uses its registered name; an
    unregistered one is [internal_error]. *)

val request_error_code : Request_error.t -> string
(** The stable [code] rendered in the default error body for a request error. *)

val error_catalogue : ?registry:registry -> unit -> (Dream.status * string) list
(** Every distinct status an application error can produce, with its documented
    description, ordered by status code. Derived from the same cases as
    {!status_of_error} plus [registry], so the two cannot drift. *)

val request_error_catalogue :
  ?status:(Request_error.t -> Dream.status) -> unit -> (Dream.status * string) list
(** The request-error catalogue under [status] (default {!status_of_request_error}). An
    API that reassigns a status passes the function it renders with. *)

val error_schema : Yojson.Safe.t
(** The schema of the default [{"error": string, "code": string}] body under the empty
    registry, registered as [ErrorMessage]. *)

val error_schema_for : ?registry:registry -> unit -> Yojson.Safe.t
(** The default error schema with [code] enumerated from every framework code plus the
    registered application names. Use it when a policy registers application errors, so
    the documented [code] union matches what the server can send. *)

val error_codes : ?registry:registry -> unit -> string list
(** Every [code] the default error body can carry, sorted and unique. *)

val framework_error_codes : string list
(** The framework's own application-error [code] values. *)

val request_error_codes : string list
(** The request-error [code] values, which share the default body schema. *)

val log_error : Dream.request -> App_error.t -> unit
(** Logs infrastructure failures with their component, operation, kind, private
    diagnostic, and the request id when {!Request_id.correlate} is installed. Expected
    application errors are not logged. *)

val error_responder :
  ?registry:registry ->
  ?status:(App_error.t -> Dream.status) ->
  body:(App_error.t -> Yojson.Safe.t) ->
  Dream.request ->
  App_error.t ->
  Dream.response Lwt.t
(** Logs, then answers with [status] (default: {!status_of_error} under [registry]) and
    the JSON [body]. *)

val request_error_responder :
  ?status:(Request_error.t -> Dream.status) ->
  body:(Request_error.t -> Yojson.Safe.t) ->
  Dream.request ->
  Request_error.t ->
  Dream.response Lwt.t

val error_message : App_error.t -> string
val request_error_message : Request_error.t -> string

val respond_error :
  ?registry:registry -> Dream.request -> App_error.t -> Dream.response Lwt.t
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

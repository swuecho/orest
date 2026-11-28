(** How errors are answered and documented: the HTTP status of every application and
    request error, the error body, and the OpenAPI catalogue derived from both.

    An API builds one policy with {!make} and passes it to its endpoints and to
    {!Orest_web_runtime.Server}. The defaults are the framework's: a [{"error", "code"}]
    body at the status {!status_of_error} assigns. An API changes the body or the status
    with one function each, and the documented responses follow from the same functions,
    so the contract and the server cannot disagree.

    Application-defined errors are described by an immutable {!registry} value rather
    than process-global state. Two APIs in one process therefore cannot observe each
    other's registrations, and a test needs no process isolation to avoid leaking one.
*)

(** {2 Application-defined errors} *)

type registry
(** The set of application-defined error statuses. Build it with {!register}; the empty
    value {!empty_registry} maps every {!App_error.application} to a server error. *)

val empty_registry : registry

val register :
  registry -> name:string -> status:Http.status -> description:string -> registry
(** [register registry ~name ~status ~description] returns [registry] with [name] mapped
    to the response it produces. Pass the result to {!make} before endpoints are
    compiled, so the generated OpenAPI document includes the status. The same [name] may
    not be registered with different metadata. An unregistered name is answered as an
    unexpected server error. *)

(** {2 The policy} *)

type t

val make :
  ?registry:registry ->
  ?schema:Yojson.Safe.t ->
  ?error_body:(App_error.t -> Yojson.Safe.t) ->
  ?error_status:(App_error.t -> Http.status) ->
  ?request_error_body:(Request_error.t -> Yojson.Safe.t) ->
  ?request_error_status:(Request_error.t -> Http.status) ->
  ?error_responses:Response.t list ->
  ?respond:(Http.request -> App_error.t -> Http.response option) ->
  ?respond_request_error:(Http.request -> Request_error.t -> Http.response option) ->
  unit ->
  t
(** Each argument defaults to the framework's choice: the [{"error", "code"}] body (with
    [details] for validation failures), the statuses of {!status_of_error} under
    [registry] and {!status_of_request_error}, and the {!error_schema} documented for
    them. [schema] is the documented schema of a custom body. [error_responses] replaces
    the derived application-error catalogue, for a surface such as a health probe or a
    public credential-checking endpoint (like login) that documents its own responses
    verbatim — including [401] or [403] on a public route. Infrastructure failures are
    logged whatever the body.

    [respond] and [respond_request_error] answer an error with any response instead of
    the JSON body: when one returns [Some response], that response is sent as is. A
    server-rendered application redirects [App_error.Missing_token] to its sign-in page
    or renders an HTML [404], and returns [None] for everything else, such as a request
    whose [Accept] header asks for JSON. Both default to [fun _ _ -> None]. The hook
    runs after infrastructure-failure logging, and for every error the policy answers:
    an endpoint's, and through [Orest_web_runtime.Server.handler] the router's [404],
    [405] (which still adds its [Allow] header), and escaped exceptions. The documented
    catalogue is unchanged, since a hook's answer is not known before it runs. *)

val respond_error : t -> Http.request -> App_error.t -> Http.response
(** The answer to an application error. An infrastructure failure is logged, correlated
    by the request's {!val:Http.request_id}. {!Orest_web_runtime.Server.handler} also
    uses it, through [Dream_adapter.respond_error], for its router-level fallbacks. *)

val respond_request_error : t -> Http.request -> Request_error.t -> Http.response
(** The answer to a malformed, oversized, or mistyped request body. *)

val error_responses : ?security:Api_contract.security -> t -> Response.t list
(** The documented application-error responses. When [security] is
    [Api_contract.No_security] and the catalogue was derived rather than supplied
    explicitly via [~error_responses], [401] and [403] are omitted. *)

val request_error_responses : t -> Response.t list
(** The documented request-error responses, for endpoints that read a body. *)

val filter_statuses : (string -> bool) -> t -> t
(** [filter_statuses keep policy] derives a policy sharing [policy]'s responders and
    request-error catalogue while keeping only application-error responses whose status
    code satisfies [keep], marked explicit so public routes keep the surviving entries.
*)

val document_unauthorized : t -> t
(** Derive a policy for a public credential-checking endpoint (such as login): keeps
    [401] from [policy]'s catalogue while omitting [403], preserving [policy]'s custom
    responders, schema, and registry. *)

val guard :
  t ->
  component:string ->
  operation:string ->
  (Http.request -> Http.response Lwt.t) ->
  Http.request ->
  Http.response Lwt.t
(** [guard policy ~component ~operation handler] catches exceptions escaping [handler]
    and answers them through [policy] as an unexpected infrastructure failure labelled
    with [component] and [operation]. [Lwt.Canceled] propagates unchanged. Endpoints
    wrap their handlers with this to label failures with the operation id; the Dream
    server wraps its whole route stack the same way through [Dream_adapter.guard]. *)

(** {2 The framework's mapping}

    For a custom body or status that starts from the framework's, and for the generated
    error index. *)

val unprocessable_entity : Http.status
(** [422], which {!type:Http.status} has no constructor for. *)

val status_of_error : ?registry:registry -> App_error.t -> Http.status
val status_of_request_error : Request_error.t -> Http.status

val error_code : ?registry:registry -> App_error.t -> string
(** The stable [code] rendered in the default error body for an application error. It is
    derived from the error constructor, never from diagnostic text, so a client can
    branch on it. A registered application error uses its registered name; an
    unregistered one is [internal_error]. *)

val request_error_code : Request_error.t -> string
(** The stable [code] rendered in the default error body for a request error. *)

val error_message : App_error.t -> string
val request_error_message : Request_error.t -> string

val error_schema : ?registry:registry -> unit -> Yojson.Safe.t
(** The schema of the default [{"error": string, "code": string}] body, registered as
    [ErrorMessage], with [code] enumerated from every framework code plus the names in
    [registry], so the documented [code] union matches what the server can send. *)

val error_catalogue :
  ?registry:registry ->
  ?status:(App_error.t -> Http.status) ->
  unit ->
  (Http.status * string) list
(** Every distinct status an application error can produce under [status] (default
    {!status_of_error} under [registry]), with its documented description, ordered by
    status code. Derived from the same cases the server answers, so the two cannot
    drift. *)

val framework_error_codes : string list
(** The framework's own application-error [code] values. *)

val request_error_codes : string list
(** The request-error [code] values, which share the default body schema. *)

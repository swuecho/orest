(** Type-safe HTTP endpoint construction.

    Every endpoint built by this module, including [Raw] ones, has an exception
    boundary: an exception escaping the handler is rendered by the endpoint's error
    responder as an unexpected infrastructure failure, so it is logged and answered in
    the endpoint's documented error format rather than by Dream's default error page.
    Lwt cancellation is propagated unchanged.

    Typed builders take a {!Route.t} rather than a path string. The route's type lists
    its path parameters as leading curried arguments of the handler, so a route such as
    [Route.(root / "api" / "articles" /: slug)] requires a handler
    [fun slug context -> ...]; the Dream pattern, the OpenAPI parameters, and the
    decoder all come from that one value. Query and header inputs still arrive through
    the request decoder as [Handler_context.params].

    [Raw] endpoints keep a path string. For them, construction checks that the declared
    [`Path] parameters match the [:name] segments exactly and raises [Invalid_argument]
    otherwise. *)

type http_method = Api_contract.http_method
type parameter_location = Api_contract.parameter_location
type parameter = Api_contract.parameter
type response = Api_contract.response
type security = Api_contract.security = No_security | Required_token | Optional_token
type json_status = [ `OK | `Created | `Accepted ]
type ('raw, 'validated) json_body = ('raw, 'validated) Api_codec.Request.t
type 'output json_response
type t
type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t
type policy

type ('context, 'request, 'output) handler =
  ('context, 'request, unit) Handler_context.t -> 'output App_effect.t

type ('context, 'request, 'input, 'output) body_handler =
  ('context, 'request, 'input) Handler_context.t -> 'output App_effect.t

val string_schema : Yojson.Safe.t
val integer_schema : Yojson.Safe.t

val parameter :
  ?description:string ->
  ?required:bool ->
  location:parameter_location ->
  name:string ->
  Yojson.Safe.t ->
  parameter

val response :
  ?schema:Yojson.Safe.t -> status:string -> description:string -> unit -> response

val error_responses : ?schema:Yojson.Safe.t -> unit -> response list
(** Every status an application error can be answered with, derived from the shared
    status policy in {!Http}, each documented with [schema] (default: the framework's
    [{"error": string}] body). *)

val request_error_responses :
  ?schema:Yojson.Safe.t ->
  ?status:(Request_error.t -> Dream.status) ->
  unit ->
  response list
(** Every status a request error can be answered with under [status] (default: the
    shared policy), documented with [schema]. An API that overrides the request-error
    status in its responder passes the same function here so the document matches. *)

val policy :
  ?error_responses:response list ->
  ?request_error_responses:response list ->
  ?respond_error:error_responder ->
  ?respond_request_error:request_error_responder ->
  unit ->
  policy
(** [policy ~error_responses ~request_error_responses ~respond_error
     ~respond_request_error ()] bundles how an API surface documents and renders errors.
    [error_responses] is the catalogue of application-error responses, defaulting to
    {!error_responses}; the compiler drops 401 and 403 from it for public endpoints,
    which cannot produce them. [request_error_responses] (default
    {!request_error_responses}) are documented only for endpoints with a JSON body, and
    a status already present in [error_responses] is not documented twice. *)

val json_response :
  ?status:json_status ->
  description:string ->
  'output Api_codec.Response.t ->
  'output json_response

val no_request : unit Request_decoder.t

module Json : sig
  val get :
    ?tags:string list ->
    ?policy:policy ->
    auth:'context Authentication.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t

  val post_result :
    ?tags:string list ->
    ?policy:policy ->
    auth:'context Authentication.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t

  val post :
    ?tags:string list ->
    ?policy:policy ->
    auth:'context Authentication.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output json_response ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val put :
    ?tags:string list ->
    ?policy:policy ->
    auth:'context Authentication.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output json_response ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val patch :
    ?tags:string list ->
    ?policy:policy ->
    auth:'context Authentication.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output json_response ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val delete :
    ?tags:string list ->
    ?policy:policy ->
    auth:'context Authentication.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    response:'output json_response ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t
end

module No_content : sig
  val delete :
    ?tags:string list ->
    ?policy:policy ->
    auth:'context Authentication.policy ->
    request:'request Request_decoder.t ->
    summary:string ->
    operation_id:string ->
    ('route, ('context, 'request, unit) handler) Route.t ->
    'route ->
    t
end

(** Explicit escape hatch for endpoints whose response pipeline is not represented by
    the typed JSON and no-content builders. *)
module Raw : sig
  val make :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?request_schema:Yojson.Safe.t ->
    ?responses:response list ->
    ?security:security ->
    meth:http_method ->
    operation_id:string ->
    summary:string ->
    string ->
    Dream.handler ->
    t

  val get :
    ?tags:string list ->
    ?parameters:parameter list ->
    ?responses:response list ->
    operation_id:string ->
    summary:string ->
    string ->
    Dream.handler ->
    t
end

val dream_route : t -> Dream.route

val dream_routes : t list -> Dream.route list
(** Raises [Invalid_argument] if two endpoints share a method and path, or share an
    [operation_id]. Both would otherwise fail silently: a shadowed route and a corrupt
    OpenAPI document. *)

val contract : t -> Api_contract.operation

val contracts : t list -> Api_contract.operation list
(** Performs the same uniqueness check as [dream_routes]. *)

val handler : t -> Dream.handler

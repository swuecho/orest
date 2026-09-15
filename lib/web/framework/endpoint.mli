(** Type-safe HTTP endpoint construction.

    Every endpoint built by this module has an exception boundary: an exception escaping
    the handler is rendered by the endpoint's error responder as an unexpected
    infrastructure failure, so it is logged and answered in the endpoint's documented
    error format rather than by Dream's default error page. Lwt cancellation is
    propagated unchanged.

    Builders take a {!Route.t} rather than a path string. The route's type lists its
    path parameters as leading curried arguments of the handler, so a route such as
    [Route.(root / "api" / "articles" /: slug)] requires a handler
    [fun slug context -> ...]; the Dream pattern, the OpenAPI parameters, and the
    decoder all come from that one value, so they cannot disagree. Query and header
    inputs still arrive through the request decoder as [Handler_context.params].

    Construction raises [Invalid_argument] if two parameters of one endpoint share a
    name and location, which OpenAPI forbids and which would decode ambiguously. *)

type http_method = Api_contract.http_method
type parameter = Api_contract.parameter
type response = Api_contract.response

type 'output response_header
(** A successful response header: its OpenAPI metadata plus a value derived from the
    endpoint's output. Build one with {!response_header} or {!derived_response_header}.
*)

type security = Api_contract.security =
  | No_security
  | Required_token of Api_contract.security_scheme
  | Optional_token of Api_contract.security_scheme

type json_status =
  [ `OK | `Created | `Accepted | `Non_Authoritative_Information | `Partial_Content ]
(** Statuses a JSON body may use. [204] and [205] must not carry one and are produced by
    {!No_content}. *)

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

val response_header :
  ?description:string ->
  ?schema:Yojson.Safe.t ->
  name:string ->
  value:string ->
  unit ->
  'output response_header
(** A header emitted with a fixed [value] on every success response and documented in
    OpenAPI. The optional [schema] defaults to a string. *)

val derived_response_header :
  ?description:string ->
  ?schema:Yojson.Safe.t ->
  name:string ->
  value:('output -> string) ->
  unit ->
  'output response_header
(** A header whose [value] is computed from the endpoint's output, for [Location],
    [ETag], or [X-Total-Count]. It is documented with the same metadata as
    {!response_header}. *)

val response :
  ?headers:Api_contract.response_header list ->
  ?schema:Yojson.Safe.t ->
  status:string ->
  description:string ->
  unit ->
  response
(** Documentation-only response, used for error catalogues. Its [headers] are static
    metadata; use {!response_header}/{!derived_response_header} on success responses to
    have values emitted. *)

val error_responses :
  ?schema:Yojson.Safe.t -> ?registry:Error_policy.registry -> unit -> response list
(** Every status an application error can be answered with, derived from the shared
    status policy in {!Error_policy}, each documented with [schema] (default:
    {!Error_policy.error_schema_for} under [registry], whose [code] enumerates every
    code the registry can produce). Pass [registry] to include application-defined
    errors registered with {!Error_policy.register}. *)

val request_error_responses :
  ?schema:Yojson.Safe.t ->
  ?registry:Error_policy.registry ->
  ?status:(Request_error.t -> Dream.status) ->
  unit ->
  response list
(** Every status a request error can be answered with under [status] (default: the
    shared policy), documented with [schema] (default: {!Error_policy.error_schema_for}
    under [registry]). An API that overrides the request-error status in its responder
    passes the same function here so the document matches. *)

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

val json_policy :
  ?request_error_status:(Request_error.t -> Dream.status) ->
  ?registry:Error_policy.registry ->
  ?schema:Yojson.Safe.t ->
  error_body:(App_error.t -> Yojson.Safe.t) ->
  request_error_body:(Request_error.t -> Yojson.Safe.t) ->
  unit ->
  policy
(** Preferred constructor for JSON error policies. [schema] drives documentation and
    defaults to {!Error_policy.error_schema_for} under [registry], so the documented
    [code] union matches the registered errors. The optional request-error status
    mapping drives both rendering and documentation. [registry] (default
    {!Error_policy.empty_registry}) supplies the statuses of application-defined errors.
    Application statuses and infrastructure logging retain the framework defaults.
    Status mappings must depend on the request-error constructor, not its diagnostic
    message. Use [policy] for custom responders or explicitly restricted catalogues. *)

val policy_respond_error : policy -> error_responder
(** [policy_respond_error policy] is the responder [policy] uses for application errors.
    {!Orest_web.Server.handler} uses it for its router-level fallbacks, so a request
    that matches no endpoint is rendered by the same policy as the endpoints. *)

type group

val group : ?prefix:string list -> ?tags:string list -> ?policy:policy -> unit -> group
(** Shared defaults for endpoints. Prefixes are literal segments, validated at
    construction; path parameters remain on each endpoint's relative route. Endpoint
    [tags] and [policy] override the group values (tags replace, not append; [[]] clears
    them). Authentication is always explicit. Route prefixes always apply; omit [group]
    to construct an endpoint outside the group. *)

val json_response :
  ?status:json_status ->
  ?headers:'output response_header list ->
  ?description:string ->
  'output Api_codec.Response.t ->
  'output json_response
(** [headers] are emitted on every successful response and documented in OpenAPI. Both
    fixed ({!response_header}) and output-derived ({!derived_response_header}) headers
    are accepted. [description] defaults to the codec's registered OpenAPI component
    name, or ["Successful response"] when it has none. *)

val no_request : unit Request_decoder.t
(** An explicit decoder for endpoints with no query or header inputs. Every builder's
    [request] argument defaults to the polymorphic {!Request_decoder.no_input}, so most
    endpoints can omit it entirely; [no_request] remains for callers that want to name
    the unit case. *)

(** {2 JSON endpoints}

    Every builder accepts [?summary], [?description], and [?deprecated]. [operation_id]
    is required; when [summary] is omitted it defaults to a humanized form of the id
    ([listTeamMembers] becomes ["List team members"]), so an endpoint whose id already
    reads as a sentence need not repeat it. Builders with a [body] require it; the
    [_optional] variants accept a request with no body and pass [None] to the handler.
    [request] is optional and defaults to no query or header inputs, so an endpoint
    without inputs does not repeat [request:no_request]; pass [~request:some_decoder] to
    decode query or header parameters. Body builders also accept [?max_body_bytes],
    overriding the server's configured limit for that one endpoint.

    The success response is [~output:<codec>], optionally with [~status] and
    [~response_description]. The description defaults to the codec's registered OpenAPI
    component name, and [~status] defaults to [OK]. For emitted headers or full control,
    pass a built [~response] instead of [~output]; exactly one of the two is required,
    and omitting both is a construction error. *)

module Json : sig
  val get :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t

  val post_result :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t

  val post :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val put :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val patch :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val post_optional :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'input option, 'output) body_handler) Route.t ->
    'route ->
    t

  val put_optional :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'input option, 'output) body_handler) Route.t ->
    'route ->
    t

  val patch_optional :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'input option, 'output) body_handler) Route.t ->
    'route ->
    t

  val delete :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    ?response:'output json_response ->
    ?output:'output Api_codec.Response.t ->
    ?response_description:string ->
    ?status:json_status ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t
end

module No_content : sig
  (** Endpoints that answer [204] with no body. Available on every method, with optional
      headers. *)

  val get :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?headers:unit response_header list ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    ('route, ('context, 'request, unit) handler) Route.t ->
    'route ->
    t

  val post :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?headers:unit response_header list ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    ('route, ('context, 'request, unit) handler) Route.t ->
    'route ->
    t

  val put :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?headers:unit response_header list ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    ('route, ('context, 'request, unit) handler) Route.t ->
    'route ->
    t

  val patch :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?headers:unit response_header list ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    ('route, ('context, 'request, unit) handler) Route.t ->
    'route ->
    t

  val delete :
    ?group:group ->
    ?tags:string list ->
    ?policy:policy ->
    ?headers:unit response_header list ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    ('route, ('context, 'request, unit) handler) Route.t ->
    'route ->
    t
end

(** {2 Controller binding}

    [Controller.Make (Config)] fixes an authentication policy and optional group once,
    so a controller does not repeat [~auth] and [~group] on every endpoint. Apply it to
    a small local module and use [Api.get] and friends; each builder mirrors the
    corresponding {!Json} or {!No_content} builder without those two arguments. *)

module Controller : sig
  module Make (Config : sig
    type context

    val auth : context Authentication.policy
    val group : group option
  end) : sig
    val get :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'output) handler) Route.t ->
      'route ->
      t

    val post_result :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'output) handler) Route.t ->
      'route ->
      t

    val post :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'input, 'output) body_handler) Route.t ->
      'route ->
      t

    val put :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'input, 'output) body_handler) Route.t ->
      'route ->
      t

    val patch :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'input, 'output) body_handler) Route.t ->
      'route ->
      t

    val delete :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'output) handler) Route.t ->
      'route ->
      t

    val delete_no_content :
      ?tags:string list ->
      ?policy:policy ->
      ?headers:unit response_header list ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      ('route, (Config.context, 'request, unit) handler) Route.t ->
      'route ->
      t

    val post_optional :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'input option, 'output) body_handler) Route.t ->
      'route ->
      t

    val put_optional :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'input option, 'output) body_handler) Route.t ->
      'route ->
      t

    val patch_optional :
      ?tags:string list ->
      ?policy:policy ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      ?response:'output json_response ->
      ?output:'output Api_codec.Response.t ->
      ?response_description:string ->
      ?status:json_status ->
      ('route, (Config.context, 'request, 'input option, 'output) body_handler) Route.t ->
      'route ->
      t

    val get_no_content :
      ?tags:string list ->
      ?policy:policy ->
      ?headers:unit response_header list ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      ('route, (Config.context, 'request, unit) handler) Route.t ->
      'route ->
      t

    val post_no_content :
      ?tags:string list ->
      ?policy:policy ->
      ?headers:unit response_header list ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      ('route, (Config.context, 'request, unit) handler) Route.t ->
      'route ->
      t

    val put_no_content :
      ?tags:string list ->
      ?policy:policy ->
      ?headers:unit response_header list ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      ('route, (Config.context, 'request, unit) handler) Route.t ->
      'route ->
      t

    val patch_no_content :
      ?tags:string list ->
      ?policy:policy ->
      ?headers:unit response_header list ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      ('route, (Config.context, 'request, unit) handler) Route.t ->
      'route ->
      t
  end
end

val contract : t -> Api_contract.operation

val dream_routes : t list -> Dream.route list
(** Raises [Invalid_argument] if two endpoints share a method and path, or share an
    [operation_id]. Both would otherwise fail silently: a shadowed route and a corrupt
    OpenAPI document. *)

val contracts : t list -> Api_contract.operation list
(** Performs the same uniqueness check as [dream_routes]. *)

val handler : t -> Dream.handler
(** The compiled handler alone, for exercising one endpoint without a router. *)

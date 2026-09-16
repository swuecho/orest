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

type security = Api_contract.security =
  | No_security
  | Required_token of Api_contract.security_scheme
  | Optional_token of Api_contract.security_scheme

type ('raw, 'validated) json_body = ('raw, 'validated) Api_codec.Request.t
type t
type error_responder = Dream.request -> App_error.t -> Dream.response Lwt.t
type request_error_responder = Dream.request -> Request_error.t -> Dream.response Lwt.t

type ('context, 'request, 'output) handler =
  ('context, 'request, unit) Handler_context.t -> 'output App_effect.t

type ('context, 'request, 'input, 'output) body_handler =
  ('context, 'request, 'input) Handler_context.t -> 'output App_effect.t

(** Success responses are built with {!Response.json}, error policies with
    {!Policy.make}, and groups with {!Group.make}; those values are not re-exported
    here, so [Endpoint] contains builders and the endpoint type only. *)

(** {2 JSON endpoints}

    Every builder accepts [?summary], [?description], and [?deprecated]. [operation_id]
    is required; when [summary] is omitted it defaults to a humanized form of the id
    ([listTeamMembers] becomes ["List team members"]), so an endpoint whose id already
    reads as a sentence need not repeat it. Builders with a [body] require it; the
    [_optional] variants accept a request with no body and pass [None] to the handler.
    [request] is optional and defaults to no query or header inputs, so an endpoint
    without inputs omits it; pass [~request:some_decoder] to decode query or header
    parameters. Body builders also accept [?max_body_bytes], overriding the server's
    configured limit for that one endpoint.

    The success response is the required [~response], a {!Response.json_response}, which
    carries the codec together with its status, description, and emitted headers. There
    is no separate codec argument, so a builder's success shape is one value. *)

module Json : sig
  val get :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t

  val post_result :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t

  val post :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val put :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val patch :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
    'route ->
    t

  val post_optional :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'input option, 'output) body_handler) Route.t ->
    'route ->
    t

  val put_optional :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'input option, 'output) body_handler) Route.t ->
    'route ->
    t

  val patch_optional :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?max_body_bytes:int ->
    ?summary:string ->
    operation_id:string ->
    body:('raw, 'input) json_body ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'input option, 'output) body_handler) Route.t ->
    'route ->
    t

  val delete :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    auth:'context Authentication.policy ->
    ?request:'request Request_decoder.t ->
    ?summary:string ->
    operation_id:string ->
    response:'output Response.json_response ->
    ('route, ('context, 'request, 'output) handler) Route.t ->
    'route ->
    t
end

module No_content : sig
  (** Endpoints that answer [204] with no body. Available on every method, with optional
      headers. *)

  val get :
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?headers:unit Response.header list ->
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
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?headers:unit Response.header list ->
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
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?headers:unit Response.header list ->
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
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?headers:unit Response.header list ->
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
    ?group:Group.t ->
    ?tags:string list ->
    ?policy:Policy.t ->
    ?headers:unit Response.header list ->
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
    val group : Group.t option
  end) : sig
    val get :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'output) handler) Route.t ->
      'route ->
      t

    val post_result :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'output) handler) Route.t ->
      'route ->
      t

    val post :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'input, 'output) body_handler) Route.t ->
      'route ->
      t

    val put :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'input, 'output) body_handler) Route.t ->
      'route ->
      t

    val patch :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'input, 'output) body_handler) Route.t ->
      'route ->
      t

    val delete :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?summary:string ->
      operation_id:string ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'output) handler) Route.t ->
      'route ->
      t

    val delete_no_content :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?headers:unit Response.header list ->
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
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'input option, 'output) body_handler) Route.t ->
      'route ->
      t

    val put_optional :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'input option, 'output) body_handler) Route.t ->
      'route ->
      t

    val patch_optional :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?description:string ->
      ?deprecated:bool ->
      ?request:'request Request_decoder.t ->
      ?max_body_bytes:int ->
      ?summary:string ->
      operation_id:string ->
      body:('raw, 'input) json_body ->
      response:'output Response.json_response ->
      ('route, (Config.context, 'request, 'input option, 'output) body_handler) Route.t ->
      'route ->
      t

    val get_no_content :
      ?tags:string list ->
      ?policy:Policy.t ->
      ?headers:unit Response.header list ->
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
      ?policy:Policy.t ->
      ?headers:unit Response.header list ->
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
      ?policy:Policy.t ->
      ?headers:unit Response.header list ->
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
      ?policy:Policy.t ->
      ?headers:unit Response.header list ->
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

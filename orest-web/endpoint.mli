(** Type-safe HTTP endpoint construction.

    Every endpoint built by this module has an exception boundary: an exception escaping
    the handler is rendered by the endpoint's error responder as an unexpected
    infrastructure failure, so it is logged and answered in the endpoint's documented
    error format rather than by Dream's default error page. Lwt cancellation is
    propagated unchanged.

    Builders take a {!Route.t} rather than a path string. The route's type lists its
    path parameters as leading curried arguments of the handler, so a route such as
    [Route.(root / "api" / "articles" /: slug)] requires a handler
    [fun slug actor _params -> ...]; the Dream pattern, the OpenAPI parameters, and the
    decoder all come from that one value, so they cannot disagree. Query and header
    inputs arrive as the handler's last argument, forced with [Lazy.force].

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
  'context -> 'request Lazy.t -> 'output App_effect.t
(** A handler's inputs are curried arguments, after the route's path parameters: the
    authentication context, then the decoded query and header parameters. A handler that
    declares no [~request] ignores the second argument ([fun actor _ -> ...]). *)

type ('context, 'request, 'input, 'output) body_handler =
  'context -> 'input -> 'request Lazy.t -> 'output App_effect.t
(** {!type-handler} with the validated body between the context and the parameters, so the
    two arguments an endpoint almost always wants come first. *)

(** Success responses are built with {!Response.json} or {!Response.no_content}, error
    policies with {!Policy.make}, and groups with {!Group.make}; those values are not
    re-exported here, so [Endpoint] contains builders and the endpoint type only. *)

(** {2 Builders}

    One builder per method. Every builder takes the success
    response as a required [~response], built by {!Response.json} for a JSON body or
    {!Response.no_content} for an empty [204]; the response value decides the status,
    the schema, and how the handler's output is rendered. There is no separate
    bodyless builder: a [204] endpoint reads like any other.

    Every builder accepts [?summary], [?description], and [?deprecated]. [operation_id]
    is required; when [summary] is omitted it defaults to a humanized form of the id
    ([listTeamMembers] becomes ["List team members"]), so an endpoint whose id already
    reads as a sentence need not repeat it. [post], [put], and [patch] require a
    [~body] codec, and the codec decides whether the request must carry one:
    {!Api_codec.Request.optional} accepts a missing body and passes [None], and
    {!Api_codec.Request.no_body} never reads it and passes [()], for a [POST] that only
    triggers an action.
    [request] is optional and defaults to no query or header inputs, so an endpoint
    without inputs omits it; pass [~request:some_decoder] to decode query or header
    parameters. Body builders also accept [?max_body_bytes], overriding the server's
    configured limit for that one endpoint. *)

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
  response:'output Response.success ->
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
  response:'output Response.success ->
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
  response:'output Response.success ->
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
  response:'output Response.success ->
  ('route, ('context, 'request, 'input, 'output) body_handler) Route.t ->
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
  response:'output Response.success ->
  ('route, ('context, 'request, 'output) handler) Route.t ->
  'route ->
  t

(** {2 Controller binding}

    [Controller.Make (Config)] fixes an authentication policy and optional group once,
    so a controller does not repeat [~auth] and [~group] on every endpoint. Apply it to
    a small local module and use [Api.get] and friends; each builder mirrors the
    top-level builder without those two arguments. *)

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
      response:'output Response.success ->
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
      response:'output Response.success ->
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
      response:'output Response.success ->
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
      response:'output Response.success ->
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
      response:'output Response.success ->
      ('route, (Config.context, 'request, 'output) handler) Route.t ->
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

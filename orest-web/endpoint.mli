(** Type-safe HTTP endpoint construction.

    Every endpoint built by this module has an exception boundary: an exception escaping
    the handler is rendered by the endpoint's error responder as an unexpected
    infrastructure failure, so it is logged and answered in the endpoint's documented
    error format rather than by a server's default error page. Lwt cancellation is
    propagated unchanged.

    An endpoint is transport-neutral: {!handle} answers an {!Http.request}. A server
    interpreter serves a list of them; the Dream one is
    [Orest_web_runtime.Dream_adapter].

    Builders take a {!Route.t} rather than a path string. The route's type lists its
    path parameters and query inputs as leading curried arguments of the handler, so a
    route such as [Route.(root / "api" / "articles" /: slug /? query)] requires a
    handler [fun slug query actor -> ...]; the route pattern, the OpenAPI parameters,
    and the decoders all come from that one value, so they cannot disagree.

    Construction raises [Invalid_argument] if two parameters of one endpoint share a
    name and location, which OpenAPI forbids and which would decode ambiguously. *)

type t

type ('context, 'output) handler = 'context -> 'output App_effect.t
(** What a handler receives after the route's path parameters and query inputs: the
    authentication context. *)

type ('context, 'input, 'output) body_handler =
  'context -> 'input -> 'output App_effect.t
(** {!type-handler} followed by the validated body. *)

(** Success responses are built with {!Response.json} or {!Response.no_content}, and
    error policies with {!Error_policy.make}; those values are not re-exported here, so
    [Endpoint] contains builders and the endpoint type only. *)

(** {2 Builders}

    One builder per method. Every builder takes the success response as a required
    [~response], built by {!Response.json} for a JSON body or {!Response.no_content} for
    an empty [204]; the response value decides the status, the schema, and how the
    handler's output is rendered. There is no separate bodyless builder: a [204]
    endpoint reads like any other.

    Every builder accepts [?summary], [?description], and [?deprecated]. [operation_id]
    is required; when [summary] is omitted it defaults to a humanized form of the id
    ([listTeamMembers] becomes ["List team members"]), so an endpoint whose id already
    reads as a sentence need not repeat it. [post], [put], and [patch] require a [~body]
    codec, and the codec decides whether the request must carry one:
    {!Api_codec.Request.optional} accepts a missing body and passes [None], and
    {!Api_codec.Request.no_body} never reads it and passes [()], for a [POST] that only
    triggers an action. Query and header inputs are part of the route ({!Route.( /? )}).
    Body builders also accept [?max_body_bytes], overriding the server's configured
    limit for that one endpoint.

    [auth] is explicit on every endpoint, so a reader sees who may call it where it is
    declared. [tags] group the operation in the OpenAPI document, and [policy] (default
    {!Error_policy.make}) decides how its errors are answered. A shared path prefix is a
    {!Route.scope}. *)

val get :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  auth:'context Authentication.policy ->
  ?summary:string ->
  operation_id:string ->
  response:'output Response.success ->
  ('route, ('context, 'output) handler) Route.t ->
  'route ->
  t

val post :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  auth:'context Authentication.policy ->
  ?max_body_bytes:int ->
  ?summary:string ->
  operation_id:string ->
  body:('raw, 'input) Api_codec.Request.t ->
  response:'output Response.success ->
  ('route, ('context, 'input, 'output) body_handler) Route.t ->
  'route ->
  t

val put :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  auth:'context Authentication.policy ->
  ?max_body_bytes:int ->
  ?summary:string ->
  operation_id:string ->
  body:('raw, 'input) Api_codec.Request.t ->
  response:'output Response.success ->
  ('route, ('context, 'input, 'output) body_handler) Route.t ->
  'route ->
  t

val patch :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  auth:'context Authentication.policy ->
  ?max_body_bytes:int ->
  ?summary:string ->
  operation_id:string ->
  body:('raw, 'input) Api_codec.Request.t ->
  response:'output Response.success ->
  ('route, ('context, 'input, 'output) body_handler) Route.t ->
  'route ->
  t

val delete :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  auth:'context Authentication.policy ->
  ?summary:string ->
  operation_id:string ->
  response:'output Response.success ->
  ('route, ('context, 'output) handler) Route.t ->
  'route ->
  t

val contract : t -> Api_contract.operation

val check_unique : t list -> unit
(** Raises [Invalid_argument] if two endpoints share a method and path, or share an
    [operation_id]. Both would otherwise fail silently: a shadowed route and a corrupt
    OpenAPI document. A server interpreter calls it before routing a list. *)

val contracts : t list -> Api_contract.operation list
(** Performs the same uniqueness check as {!check_unique}. *)

val handle : t -> Http.request -> Http.response Lwt.t
(** The compiled handler. The request's {!val:Http.path_param}s are the values a router
    matched for the route's parameters. *)

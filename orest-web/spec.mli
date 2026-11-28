(** An endpoint described without its handler: method, route, inputs, body, response,
    documented security, error policy, and documentation.

    A server turns a spec into an {!Endpoint.t} with {!Endpoint.implement}, attaching a
    handler and the authentication policy that resolves the documented security. Tools
    read a spec's {!contract} without wiring any service. A client formats the spec's
    route and encodes its body, so the server and its clients share one description.

    [('fn, 'r, 'bw, 'b, 'out, 'ow) t] reads: the route turns ['fn] into ['r] (see
    {!Route.t}); a client sends a ['bw] body that validates into the ['b] a handler
    receives; a handler returns ['out] and a client decodes ['ow]. The server
    instantiates ['r] as [context -> 'b -> 'out App_effect.t], and a client as its own
    call type. Define a spec that both use as a [unit ->] function, so ['r] stays
    polymorphic; a value would fix ['r] at its first use. An interface declaring the
    spec as [unit -> ...] rejects a value definition where it is written.

    Every builder takes [~security], the documented half of an authentication policy
    ({!Authentication.Security}), so a reader sees who may call the operation where it
    is declared. A builder without a body uses {!Api_codec.Request.no_body}, so its
    handler receives [()] as its body. [operation_id] is required; when [summary] is
    omitted it defaults to a humanized form of the id ([listTeamMembers] becomes
    ["List team members"]). [tags] group the operation in the OpenAPI document, and
    [policy] (default {!Error_policy.make}) decides how its errors are answered. Body
    builders accept [?max_body_bytes], overriding the server's configured limit for this
    operation. [post] and [patch] accept [?idempotent] (default [false]): a client may
    then send an [Idempotency-Key] and retry safely ({!Idempotency}).

    Construction raises [Invalid_argument] if two parameters of one operation share a
    name and location, which OpenAPI forbids and which would decode ambiguously. *)

(** Whether an endpoint accepts a request body, witnessed at the type level so handlers
    and clients of bodyless operations ([get], [delete], [post_no_body]) do not carry a
    dummy [()] argument. *)
type ('bw, 'b, 'ret, 'h, 'c) body_arity =
  | No_body : (unit, unit, 'ret, 'ret, 'ret) body_arity
  | Body : ('bw, 'b, 'ret, 'b -> 'ret, 'bw -> 'ret) body_arity

type ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t

type ('fn, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body =
  ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'b -> 'ret, 'bw -> 'ret) t
(** A spec whose request carries a body: [post], [put], [patch]. *)

type ('fn, 'r, 'ret, 'out, 'ow) no_body =
  ('fn, 'r, unit, unit, 'out, 'ow, 'ret, 'ret, 'ret) t
(** A spec whose request carries no body: [get], [delete], [post_no_body]. *)

type ('fn, 'r, 'ret, 'body, 'out) wire =
  ('fn, 'r, 'ret, 'body, 'body, 'out, 'out) with_body
(** A wire-level spec where server and client share the request body and response wire
    types. Controllers attach server-only domain validation and response projection
    through {!validate_body} and {!contramap_response}, keeping the API contract library
    free of server application types. *)

type ('fn, 'r, 'ret, 'bw, 'b, 'out) wire_response =
  ('fn, 'r, 'ret, 'bw, 'b, 'out, 'out) with_body
(** A spec with a validated request body whose response type is shared between server
    and client. *)

type ('fn, 'r, 'ret, 'out) wire_no_body = ('fn, 'r, 'ret, 'out, 'out) no_body
(** A wire-level spec whose request carries no body. *)

val get :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  ?summary:string ->
  security:Api_contract.security ->
  operation_id:string ->
  response:('out, 'ow) Response.success ->
  ('fn, 'r) Route.t ->
  ('fn, 'r, 'ret, 'out, 'ow) no_body

val delete :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  ?summary:string ->
  security:Api_contract.security ->
  operation_id:string ->
  response:('out, 'ow) Response.success ->
  ('fn, 'r) Route.t ->
  ('fn, 'r, 'ret, 'out, 'ow) no_body

val post_no_body :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  ?idempotent:bool ->
  ?summary:string ->
  security:Api_contract.security ->
  operation_id:string ->
  response:('out, 'ow) Response.success ->
  ('fn, 'r) Route.t ->
  ('fn, 'r, 'ret, 'out, 'ow) no_body
(** A [POST] operation that triggers an action without reading a request body. *)

val post :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  ?max_body_bytes:int ->
  ?idempotent:bool ->
  ?summary:string ->
  security:Api_contract.security ->
  operation_id:string ->
  body:('bw, 'b) Api_codec.Request.t ->
  response:('out, 'ow) Response.success ->
  ('fn, 'r) Route.t ->
  ('fn, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body

val put :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  ?max_body_bytes:int ->
  ?summary:string ->
  security:Api_contract.security ->
  operation_id:string ->
  body:('bw, 'b) Api_codec.Request.t ->
  response:('out, 'ow) Response.success ->
  ('fn, 'r) Route.t ->
  ('fn, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body

val patch :
  ?tags:string list ->
  ?policy:Error_policy.t ->
  ?description:string ->
  ?deprecated:bool ->
  ?max_body_bytes:int ->
  ?idempotent:bool ->
  ?summary:string ->
  security:Api_contract.security ->
  operation_id:string ->
  body:('bw, 'b) Api_codec.Request.t ->
  response:('out, 'ow) Response.success ->
  ('fn, 'r) Route.t ->
  ('fn, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body

val contract : ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> Api_contract.operation
val route : ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> ('fn, 'r) Route.t

val arity :
  ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> ('bw, 'b, 'ret, 'h, 'c) body_arity

val body :
  ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> ('bw, 'b) Api_codec.Request.t

val response :
  ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> ('out, 'ow) Response.success

val policy : ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> Error_policy.t
val max_body_bytes : ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> int option

val idempotent : ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> bool
(** Whether the operation accepts an [Idempotency-Key] ({!Idempotency}): [post],
    [post_no_body], and [patch] take [~idempotent:true], which also documents the
    optional header. *)

(** {2 Server-side adaptation}

    Keep wire specs independent of server application types, then adapt the validated
    body and handler output where the endpoint is implemented. Neither combinator alters
    the documented contract or the client's wire types. *)

val validate_body :
  ('b -> 'next Validation.t) ->
  ('fn, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body ->
  ('fn, 'r, 'ret, 'bw, 'next, 'out, 'ow) with_body
(** [validate_body check spec] chains [check] onto [spec]'s request-body validation (via
    {!Api_codec.Request.and_then}), changing the body type the handler receives without
    altering the wire format or OpenAPI schema. *)

val contramap_response :
  ('next -> 'out) ->
  ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t ->
  ('fn, 'r, 'bw, 'b, 'next, 'ow, 'ret, 'h, 'c) t
(** [contramap_response f spec] adapts the handler's return value before rendering (via
    {!Response.contramap}), changing what the handler returns without altering the wire
    format, client decoding, or OpenAPI schema. *)

(** {2 Scoped builders}

    A feature module often shares [tags], [security], [policy], and a route prefix
    across all its operations. {!Scope} binds those defaults once into polymorphic
    builders so individual specs only name what differs. *)

module type SCOPE = sig
  type 'a prefix
  (** The handler-argument prefix added by {!scope}: ['a] for a static or empty prefix,
      or [param -> 'a] for a parameterized prefix such as [/api/projects/:project]. *)

  val tags : string list
  val security : Api_contract.security
  val policy : Error_policy.t option
  val scope : ('h, 'r) Route.t -> ('h prefix, 'r) Route.t
end

(** Empty defaults for {!Scope}: no tags, {!Authentication.Security.public}, default
    error policy, and the identity route prefix. Include it inside a {!Scope} argument
    and override only the fields a feature shares. *)
module Defaults : sig
  type 'a prefix = 'a

  val tags : string list
  val security : Api_contract.security
  val policy : Error_policy.t option
  val scope : ('h, 'r) Route.t -> ('h, 'r) Route.t
end

module Scope (S : SCOPE) : sig
  val get :
    ?tags:string list ->
    ?policy:Error_policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    ?summary:string ->
    ?security:Api_contract.security ->
    operation_id:string ->
    response:('out, 'ow) Response.success ->
    ('fn, 'r) Route.t ->
    ('fn S.prefix, 'r, 'ret, 'out, 'ow) no_body

  val delete :
    ?tags:string list ->
    ?policy:Error_policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    ?summary:string ->
    ?security:Api_contract.security ->
    operation_id:string ->
    response:('out, 'ow) Response.success ->
    ('fn, 'r) Route.t ->
    ('fn S.prefix, 'r, 'ret, 'out, 'ow) no_body

  val post_no_body :
    ?tags:string list ->
    ?policy:Error_policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    ?idempotent:bool ->
    ?summary:string ->
    ?security:Api_contract.security ->
    operation_id:string ->
    response:('out, 'ow) Response.success ->
    ('fn, 'r) Route.t ->
    ('fn S.prefix, 'r, 'ret, 'out, 'ow) no_body

  val post :
    ?tags:string list ->
    ?policy:Error_policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    ?max_body_bytes:int ->
    ?idempotent:bool ->
    ?summary:string ->
    ?security:Api_contract.security ->
    operation_id:string ->
    body:('bw, 'b) Api_codec.Request.t ->
    response:('out, 'ow) Response.success ->
    ('fn, 'r) Route.t ->
    ('fn S.prefix, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body

  val put :
    ?tags:string list ->
    ?policy:Error_policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    ?max_body_bytes:int ->
    ?summary:string ->
    ?security:Api_contract.security ->
    operation_id:string ->
    body:('bw, 'b) Api_codec.Request.t ->
    response:('out, 'ow) Response.success ->
    ('fn, 'r) Route.t ->
    ('fn S.prefix, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body

  val patch :
    ?tags:string list ->
    ?policy:Error_policy.t ->
    ?description:string ->
    ?deprecated:bool ->
    ?max_body_bytes:int ->
    ?idempotent:bool ->
    ?summary:string ->
    ?security:Api_contract.security ->
    operation_id:string ->
    body:('bw, 'b) Api_codec.Request.t ->
    response:('out, 'ow) Response.success ->
    ('fn, 'r) Route.t ->
    ('fn S.prefix, 'r, 'ret, 'bw, 'b, 'out, 'ow) with_body
end

(** {2 Lists of specs} *)

type any =
  | Any : ('fn, 'r, 'bw, 'b, 'out, 'ow, 'ret, 'h, 'c) t -> any
      (** A spec whose types are forgotten, for a list that tools read. *)

val contracts : any list -> Api_contract.operation list
(** Raises [Invalid_argument] if two operations share a method and path, or share an
    [operation_id]. Both would otherwise fail silently: a shadowed route and a corrupt
    OpenAPI document. *)

val check_unique : Api_contract.operation list -> unit
(** The uniqueness check of {!contracts}, for operations from any source. *)

val reformat : any -> Http.request -> (Route.target, App_error.t) result
(** [reformat spec request] parses the request's path parameters and query and header
    inputs with the spec's route, and prints them back: the {!Route.target} a client
    would send for the same arguments. It needs no argument types, so a test can check
    every spec's route codecs for canonical printing. *)

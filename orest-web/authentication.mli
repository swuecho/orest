(** Typed authentication policies for HTTP endpoints. *)

type 'principal authenticate = string -> 'principal App_effect.t

type 'principal authenticated
(** Evidence that a request contained a token accepted by [authenticate]. *)

type 'context policy
(** An authentication policy whose type parameter is the context delivered to an
    endpoint handler. *)

val public : unit policy

val optional :
  ?name:string ->
  ?description:string ->
  ?kind:Api_contract.scheme_kind ->
  ?accept:string list ->
  scheme:string ->
  'principal authenticate ->
  'principal authenticated option policy
(** [scheme] is the [Authorization] scheme clients send and the scheme documented in
    OpenAPI. [accept] lists the wire schemes the policy will parse, defaulting to
    [[scheme]]; it lets a standard scheme be introduced while old clients keep sending
    the previous one. [kind] selects the documented shape: [Header_token] (default,
    OpenAPI [apiKey] with the complete value) or [Http_bearer] (OpenAPI HTTP bearer, so
    generated clients format the header). The OpenAPI security scheme is derived from
    [scheme]: its key is [name] (default [<scheme>Auth]) and its text is [description]
    (default depends on [kind]). *)

val required :
  ?name:string ->
  ?description:string ->
  ?kind:Api_contract.scheme_kind ->
  ?accept:string list ->
  scheme:string ->
  'principal authenticate ->
  'principal authenticated policy

type 'principal scheme = {
  optional : 'principal authenticated option policy;
  required : 'principal authenticated policy;
}
(** The two authenticating policies of one token scheme, built once per API from its
    [authenticate] function and handed to controllers. *)

val scheme :
  ?name:string ->
  ?description:string ->
  ?kind:Api_contract.scheme_kind ->
  ?accept:string list ->
  scheme:string ->
  'principal authenticate ->
  'principal scheme

val bearer :
  ?name:string ->
  ?description:string ->
  ?accept:string list ->
  'principal authenticate ->
  'principal scheme
(** The standard [Authorization: Bearer <token>] form, documented as an OpenAPI HTTP
    bearer scheme. Equivalent to [scheme ~kind:Http_bearer ~scheme:"Bearer"]. *)

val map : ('context -> 'projected) -> 'context policy -> 'projected policy
(** [map projection policy] delivers [projection context] to the handler instead of the
    policy's own context, leaving the documented security unchanged. A controller whose
    handlers only need the acting user projects once — [map user_id scheme.required] has
    type [User_id.t policy] — rather than unwrapping the principal in every handler. *)

val map_effect :
  ('context -> 'projected App_effect.t) -> 'context policy -> 'projected policy
(** {!map} for a projection that can fail or read a port: the effect runs after
    authentication and before the handler, so its error is rendered by the endpoint's
    error policy like any other. Use it when the context is loaded from the principal
    rather than computed from it. *)

val security : 'context policy -> Api_contract.security
val resolve : 'context policy -> Dream.request -> 'context App_effect.t
val principal : 'principal authenticated -> 'principal
val encoded_token : 'principal authenticated -> string

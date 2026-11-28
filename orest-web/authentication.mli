(** Typed authentication policies for HTTP endpoints.

    A policy pairs the security an operation documents with the function that resolves a
    request into the context its handler receives. {!make} is the general constructor,
    reading anything on the request (a cookie, a header, the peer address); {!public},
    {!val:scheme}, and {!bearer} are built with it for the common token forms. *)

type 'principal authenticate = string -> 'principal App_effect.t

type 'principal authenticated
(** Evidence that a request contained a token accepted by [authenticate]. *)

type 'context policy
(** An authentication policy whose type parameter is the context delivered to an
    endpoint handler. *)

(** What a policy documents, without the function that resolves it.

    An endpoint's {!Spec} carries this half, so the API description can be shared by a
    server and a client without the server's [authenticate] function. A policy built by
    {!val:scheme} or {!val:bearer} with the same arguments documents exactly the same
    security, and [Endpoint.implement] rejects a policy that does not. *)
module Security : sig
  type pair = { optional : Api_contract.security; required : Api_contract.security }

  val public : Api_contract.security

  val scheme :
    ?name:string ->
    ?description:string ->
    ?kind:Api_contract.scheme_kind ->
    scheme:string ->
    unit ->
    pair
  (** The two documented securities of one token scheme, with {!val:scheme}'s defaults.
  *)

  val bearer : ?name:string -> ?description:string -> unit -> pair
  (** The documented securities of {!val:bearer}. *)

  val cookie : ?name:string -> ?description:string -> cookie:string -> unit -> pair
  (** The documented securities of a credential carried in the cookie named [cookie],
      such as a signed session: an OpenAPI [apiKey] scheme [in: cookie]. The cookie name
      is carried by the {!Openapi.Api_contract.Cookie_token} kind; the scheme's key is
      [name] (default [<cookie>Auth]) and its text is [description]. A policy enforcing
      it is built with {!make}, which reads the cookie with {!Http.cookie}. *)
end

val make :
  security:Api_contract.security ->
  (Http.request -> 'context App_effect.t) ->
  'context policy
(** [make ~security resolve] is the general policy: [resolve] reads whatever the request
    carries and returns the handler's context, or fails (typically with
    [App_error.Missing_token] or [App_error.Unauthorized]); [security] is what the
    contract documents for it, normally one half of a {!Security.pair}. Every other
    constructor here is [make] with a fixed [resolve]: {!public} is
    [make ~security:Security.public (fun _ -> App_effect.return ())]. A policy for a
    signed session cookie is

    {[
    let session = Authentication.Security.cookie ~cookie:"session_token" ()

    let signed_in =
      Authentication.make ~security:session.required (fun request ->
          match Http.cookie request "session_token" with
          | None -> App_effect.fail App_error.Missing_token
          | Some value -> verify_session value)
    ]} *)

val public : unit policy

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
(** [scheme] is the [Authorization] scheme clients send and the scheme documented in
    OpenAPI. [accept] lists the wire schemes the policy will parse, defaulting to
    [[scheme]]; it lets a standard scheme be introduced while old clients keep sending
    the previous one. [kind] selects the documented shape: [Header_token] (default,
    OpenAPI [apiKey] with the complete value) or [Http_bearer] (OpenAPI HTTP bearer, so
    generated clients format the header). The OpenAPI security scheme is derived from
    [scheme]: its key is [name] (default [<scheme>Auth]) and its text is [description]
    (default depends on [kind]). Raises [Invalid_argument] for a [Cookie_token] kind,
    which a policy reading [Authorization] would not enforce; see {!Security.cookie}. *)

val bearer :
  ?name:string ->
  ?description:string ->
  ?accept:string list ->
  'principal authenticate ->
  'principal scheme
(** The standard [Authorization: Bearer <token>] form, documented as an OpenAPI HTTP
    bearer scheme. Equivalent to [scheme ~kind:Http_bearer ~scheme:"Bearer"]. *)

val cookie :
  ?name:string ->
  ?description:string ->
  cookie:string ->
  'principal authenticate ->
  'principal scheme
(** A credential carried in the cookie named [cookie], documented with
    {!Security.cookie}. Reads the raw value via {!Http.cookie}, failing with
    [App_error.Missing_token] when absent on [required]. *)

val map : ('context -> 'projected) -> 'context policy -> 'projected policy
(** [map projection policy] delivers [projection context] to the handler instead of the
    policy's own context, leaving the documented security unchanged. A controller whose
    handlers only need the acting user projects once — [map user_id scheme.required] has
    type [User_id.t policy] — rather than unwrapping the principal in every handler. *)

val map_effect :
  ('context -> 'projected App_effect.t) -> 'context policy -> 'projected policy
(** Effectful {!map}: refines or enriches an authenticated context (for example loading
    a record or checking an invariant) while leaving the documented security unchanged.
*)

val security : 'context policy -> Api_contract.security
val resolve : 'context policy -> Http.request -> 'context App_effect.t
val principal : 'principal authenticated -> 'principal
val encoded_token : 'principal authenticated -> string

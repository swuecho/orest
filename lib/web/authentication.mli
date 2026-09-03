(** Typed authentication policies for HTTP endpoints. *)

type 'principal authenticate = string -> 'principal App_effect.t

type 'principal authenticated
(** Evidence that a request contained a token accepted by [authenticate]. *)

type 'context policy
(** An authentication policy whose type parameter is the context delivered to an
    endpoint handler. *)

val public : unit policy
val optional :
  scheme:string ->
  'principal authenticate ->
  'principal authenticated option policy

val required :
  scheme:string -> 'principal authenticate -> 'principal authenticated policy

val security : 'context policy -> Api_contract.security
val resolve : 'context policy -> Dream.request -> 'context App_effect.t
val principal : 'principal authenticated -> 'principal
val encoded_token : 'principal authenticated -> string

val request_token : scheme:string -> Dream.request -> string option
(** [request_token ~scheme request] extracts the credential from an
    [Authorization: <scheme> <credential>] header without authenticating it. *)

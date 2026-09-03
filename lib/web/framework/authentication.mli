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
  scheme:string ->
  'principal authenticate ->
  'principal authenticated option policy
(** [scheme] is the [Authorization] scheme clients send. The OpenAPI security scheme is
    derived from it: its key is [name] (default [<scheme>Auth]) and its text is
    [description] (default ["Use the complete value: <scheme> <credential>"]). *)

val required :
  ?name:string ->
  ?description:string ->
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
  scheme:string ->
  'principal authenticate ->
  'principal scheme

val security : 'context policy -> Api_contract.security
val resolve : 'context policy -> Dream.request -> 'context App_effect.t
val principal : 'principal authenticated -> 'principal
val encoded_token : 'principal authenticated -> string

(** Typed authentication contexts for RealWorld HTTP endpoints. *)

type authenticate = string -> (Realworld.user, App_error.t) result Lwt.t

type authenticated
(** Evidence that a request contained a token accepted by [authenticate]. *)

type 'context policy
(** An authentication policy whose type parameter is the context delivered to an
    endpoint handler. *)

val public : unit policy
val optional : authenticate -> authenticated option policy
val required : authenticate -> authenticated policy
val security : 'context policy -> Api_contract.security
val resolve : 'context policy -> Dream.request -> ('context, App_error.t) result Lwt.t
val user : authenticated -> Realworld.user
val user_id : authenticated -> User_id.t
val encoded_token : authenticated -> string
val optional_user_id : authenticated option -> User_id.t option

val request_token : Dream.request -> string option
(** [request_token request] extracts the payload of a [Authorization: Token <payload>]
    header without authenticating it. *)

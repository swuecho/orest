(** Use cases for a user's machine credentials: mint, list, and revoke API keys. The
    plaintext secret is returned only by {!create} and is never stored. *)

type t = { keys : Api_key_port.t; secrets : Api_key_secret.t }
(** What the service reads and writes through. *)

val create :
  t ->
  actor:User_id.t ->
  name:string ->
  expires_at:Ptime.t option ->
  (Api_key.t * string) App_effect.t

val list : t -> actor:User_id.t -> Api_key.t list App_effect.t
val revoke : t -> actor:User_id.t -> Api_key_id.t -> Api_key.t option App_effect.t

(** The bearer authenticator that accepts both JWTs and machine credentials. *)

val create :
  tokens:Token_service.t ->
  accounts:Account_port.t ->
  keys:Api_key_port.t ->
  secrets:Api_key_secret.t ->
  string ->
  Account.t App_effect.t

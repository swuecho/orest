(** Hashing and verification of passwords. *)

type t = private {
  hash : New_password.t -> Password_hash.t;
  verify : password:Password.t -> Password_hash.t -> bool;
}

val create :
  hash:(New_password.t -> Password_hash.t) ->
  verify:(password:Password.t -> Password_hash.t -> bool) ->
  t

(** Hashing and verification of passwords. *)

type t = {
  hash : New_password.t -> Password_hash.t;
  verify : password:Password.t -> Password_hash.t -> bool;
}

(** A plaintext password that satisfies the registration policy. *)

type t

val parse : string -> (t, string) result
val to_string : t -> string

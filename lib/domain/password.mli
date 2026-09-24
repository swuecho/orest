(** A plaintext password supplied for authentication. *)

type t

val parse : string -> (t, string) result
val to_string : t -> string

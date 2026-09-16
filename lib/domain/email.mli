(** A validated email address. *)
type t

val parse : string -> (t, string) result
val to_string : t -> string

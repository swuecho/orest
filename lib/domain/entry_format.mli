type t
(** The declared syntax of an entry's content. *)

val all : t list
val to_string : t -> string
val of_string : string -> (t, string) result
val default : t
val equal : t -> t -> bool

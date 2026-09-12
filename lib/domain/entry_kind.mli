type t
(** The kind of content an entry holds. *)

val all : t list
val to_string : t -> string

val of_string : string -> (t, string) result
(** Accepts the canonical names, case-insensitively. *)

val equal : t -> t -> bool
val compare : t -> t -> int

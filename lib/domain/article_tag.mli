type t

val parse : string -> (t, string) result
val compare : t -> t -> int
val to_string : t -> string

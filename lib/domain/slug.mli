type t

val with_suffix : title:string -> suffix:string -> t
val of_title : string -> t
val parse : string -> (t, string) result
val to_string : t -> string

type t
val generate : title:string -> t
val of_title : string -> t
val parse : string -> (t, string) result
val to_string : t -> string

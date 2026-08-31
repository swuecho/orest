type t = private { list : unit -> string list App_effect.t }

val create : Realworld_tag_port.t -> t

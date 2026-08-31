type t = { list : unit -> string list App_effect.t }

let create (repository : Realworld_tag_port.t) = { list = repository.list }

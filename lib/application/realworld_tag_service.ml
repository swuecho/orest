type t = { list : unit -> (string list, App_error.t) result Lwt.t }

let create (repository : Realworld_tag_port.t) =
  { list = repository.list }

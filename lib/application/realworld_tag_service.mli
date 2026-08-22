type t = private { list : unit -> (string list, App_error.t) result Lwt.t }
val create : Realworld_repository.tags -> t

type t = { list : unit -> (string list, App_error.t) result Lwt.t }

let create (repository : Realworld_repository.tags) =
  { list = (fun () -> Realworld_service_support.repository (repository.list ())) }

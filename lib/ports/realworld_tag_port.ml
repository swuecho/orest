type 'a result_lwt = ('a, Repository_error.t) result Lwt.t

type t = { list : unit -> string list result_lwt }

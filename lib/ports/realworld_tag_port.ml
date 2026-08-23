type 'a result_lwt = ('a, App_error.t) result Lwt.t

type t = { list : unit -> string list result_lwt }

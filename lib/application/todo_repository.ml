type t =
  { list : unit -> (Todo.t list, App_error.t) result Lwt.t;
    find : int64 -> (Todo.t option, App_error.t) result Lwt.t;
    create : Todo.create -> (Todo.t, App_error.t) result Lwt.t;
    patch : int64 -> Todo.patch -> (Todo.t option, App_error.t) result Lwt.t;
    delete : int64 -> (unit, App_error.t) result Lwt.t;
    delete_all : unit -> (unit, App_error.t) result Lwt.t }

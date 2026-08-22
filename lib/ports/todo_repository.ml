type t =
  { list : unit -> (Todo.t list, Repository_error.t) result Lwt.t;
    find : int64 -> (Todo.t option, Repository_error.t) result Lwt.t;
    create : Todo.create -> (Todo.t, Repository_error.t) result Lwt.t;
    patch : int64 -> Todo.patch -> (Todo.t option, Repository_error.t) result Lwt.t;
    delete : int64 -> (unit, Repository_error.t) result Lwt.t;
    delete_all : unit -> (unit, Repository_error.t) result Lwt.t }

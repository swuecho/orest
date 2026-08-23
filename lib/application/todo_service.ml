type t =
  { list : unit -> (Todo.t list, App_error.t) result Lwt.t;
    get : int64 -> (Todo.t, App_error.t) result Lwt.t;
    create : Todo.create -> (Todo.t, App_error.t) result Lwt.t;
    patch : int64 -> Todo.patch -> (Todo.t, App_error.t) result Lwt.t;
    delete : int64 -> (unit, App_error.t) result Lwt.t;
    delete_all : unit -> (unit, App_error.t) result Lwt.t }

let create (repository : Todo_repository.t) =
  { list = (fun () -> Application_result.repository (repository.list ()));
    get =
      (fun id ->
        repository.find id
        |> Application_result.repository
        |> Lwt.map
             (fun result ->
               Result.bind result (Application_result.require "todo not found")));
    create = (fun todo -> Application_result.repository (repository.create todo));
    patch =
      (fun id changes ->
        repository.patch id changes
        |> Application_result.repository
        |> Lwt.map
             (fun result ->
               Result.bind result (Application_result.require "todo not found")));
    delete = (fun id -> Application_result.repository (repository.delete id));
    delete_all =
      (fun () -> Application_result.repository (repository.delete_all ())) }

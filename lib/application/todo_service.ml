type t =
  { list : unit -> (Todo.t list, App_error.t) result Lwt.t;
    get : int64 -> (Todo.t, App_error.t) result Lwt.t;
    create : Todo.create -> (Todo.t, App_error.t) result Lwt.t;
    patch : int64 -> Todo.patch -> (Todo.t, App_error.t) result Lwt.t;
    delete : int64 -> (unit, App_error.t) result Lwt.t;
    delete_all : unit -> (unit, App_error.t) result Lwt.t }

let require_todo = function
  | Some todo -> Ok todo
  | None -> Error (App_error.Not_found "todo not found")

let create (repository : Todo_repository.t) =
  { list = repository.list;
    get =
      (fun id ->
        repository.find id
        |> Lwt.map (fun result -> Result.bind result require_todo));
    create = repository.create;
    patch =
      (fun id changes ->
        repository.patch id changes
        |> Lwt.map (fun result -> Result.bind result require_todo));
    delete = repository.delete;
    delete_all = repository.delete_all }

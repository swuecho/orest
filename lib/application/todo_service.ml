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

let map_repository operation =
  Lwt.map
    (Result.map_error (fun (Repository_error.Failure details) ->
         App_error.Repository_failure details))
    operation

let create (repository : Todo_repository.t) =
  { list = (fun () -> map_repository (repository.list ()));
    get =
      (fun id ->
        repository.find id
        |> map_repository
        |> Lwt.map (fun result -> Result.bind result require_todo));
    create = (fun todo -> map_repository (repository.create todo));
    patch =
      (fun id changes ->
        repository.patch id changes
        |> map_repository
        |> Lwt.map (fun result -> Result.bind result require_todo));
    delete = (fun id -> map_repository (repository.delete id));
    delete_all = (fun () -> map_repository (repository.delete_all ())) }

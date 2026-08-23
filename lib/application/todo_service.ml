type t =
  { list : unit -> (Todo.t list, App_error.t) result Lwt.t;
    get : int64 -> (Todo.t, App_error.t) result Lwt.t;
    create : Todo.create -> (Todo.t, App_error.t) result Lwt.t;
    patch : int64 -> Todo.patch -> (Todo.t, App_error.t) result Lwt.t;
    delete : int64 -> (unit, App_error.t) result Lwt.t;
    delete_all : unit -> (unit, App_error.t) result Lwt.t }

let create (repository : Todo_repository.t) =
  { list = repository.list;
    get =
      (fun id ->
        repository.find id
        |> Application_result.required ~resource:"todo not found");
    create = repository.create;
    patch =
      (fun id changes ->
        repository.patch id changes
        |> Application_result.required ~resource:"todo not found");
    delete = repository.delete;
    delete_all = repository.delete_all }

type t = {
  list : unit -> Todo.t list App_effect.t;
  get : int64 -> Todo.t App_effect.t;
  create : Todo.create -> Todo.t App_effect.t;
  patch : int64 -> Todo.patch -> Todo.t App_effect.t;
  delete : int64 -> unit App_effect.t;
  delete_all : unit -> unit App_effect.t;
}

let create (repository : Todo_repository.t) =
  {
    list = repository.list;
    get =
      (fun id ->
        repository.find id |> Application_result.required ~resource:"todo not found");
    create = repository.create;
    patch =
      (fun id changes ->
        repository.patch id changes
        |> Application_result.required ~resource:"todo not found");
    delete = repository.delete;
    delete_all = repository.delete_all;
  }

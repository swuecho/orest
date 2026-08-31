type t = {
  list : unit -> Todo.t list App_effect.t;
  find : int64 -> Todo.t option App_effect.t;
  create : Todo.create -> Todo.t App_effect.t;
  patch : int64 -> Todo.patch -> Todo.t option App_effect.t;
  delete : int64 -> unit App_effect.t;
  delete_all : unit -> unit App_effect.t;
}

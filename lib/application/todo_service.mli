(** Todo use cases. Construct services from an outbound port so callers cannot bypass
    the application's not-found policy by constructing a service record directly. *)

type t = private {
  list : unit -> Todo.t list App_effect.t;
  get : int64 -> Todo.t App_effect.t;
  create : Todo.create -> Todo.t App_effect.t;
  patch : int64 -> Todo.patch -> Todo.t App_effect.t;
  delete : int64 -> unit App_effect.t;
  delete_all : unit -> unit App_effect.t;
}

val create : Todo_repository.t -> t

(** Semantic failures exposed by application-owned outbound ports and use cases. *)
type t =
  | Not_found of string
  | Forbidden of string
  | Conflict of string
  | Dependency_failure of App_error.t

val of_dependency : App_error.t -> t
val required : resource:string -> ('a option, t) result Lwt.t -> ('a, t) result Lwt.t

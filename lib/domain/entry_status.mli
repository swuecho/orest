type t =
  | Active
  | Archived
      (** An entry's lifecycle state. Archived entries remain readable but are hidden
          from default listings and reject new versions until unarchived. *)

val all : t list
val to_string : t -> string
val of_string : string -> (t, string) result
val default : t
val equal : t -> t -> bool
val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result

val t_openapi_schema : Yojson.Safe.t
(** Wire codec: a string whose enum is the closed set of statuses. *)

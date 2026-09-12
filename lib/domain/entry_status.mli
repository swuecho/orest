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

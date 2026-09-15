type t =
  | Project
  | Private
      (** Who may read an entry: [Project] for every project member, [Private] for its
          creator and project admins or owners. *)

val all : t list
val to_string : t -> string
val of_string : string -> (t, string) result
val default : t
val equal : t -> t -> bool
val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result

val t_openapi_schema : Yojson.Safe.t
(** Wire codec: a string whose enum is the closed set of visibilities. *)

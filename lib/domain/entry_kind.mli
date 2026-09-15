type t
(** The kind of content an entry holds. *)

val all : t list
val to_string : t -> string

val of_string : string -> (t, string) result
(** Accepts the canonical names, case-insensitively. *)

val equal : t -> t -> bool
val compare : t -> t -> int
val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result

val t_openapi_schema : Yojson.Safe.t
(** Wire codec: a string whose enum is the closed set of kinds. *)

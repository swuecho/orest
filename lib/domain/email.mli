(** A validated email address. *)

type t

val parse : string -> (t, string) result
val to_string : t -> string
val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result

val t_openapi_schema : Yojson.Safe.t
(** Wire codec: a plain JSON string. *)

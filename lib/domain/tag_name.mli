type t
(** A free-form label such as [prod], [staging], or [dev].

    Tags are normalized to lowercase and validated on the way in; they need not be
    declared anywhere before they are assigned to an entry. *)

val parse : string -> (t, string) result
val to_string : t -> string
val compare : t -> t -> int
val equal : t -> t -> bool
val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result

val t_openapi_schema : Yojson.Safe.t
(** Wire codec: a plain JSON string. *)

(** RFC 3339 timestamps on the wire, [Ptime.t] in records.

    Declared as [Timestamp.t] in a DTO record, the derivers pick up {!to_yojson},
    {!of_yojson}, and {!t_openapi_schema}, so the record holds the domain's [Ptime.t]
    directly and the [date-time] format is documented without an attribute. *)

type t = Ptime.t

val to_string : t -> string
(** UTC with microsecond precision, for example [1970-01-01T00:00:00.000000-00:00]. *)

val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result
val t_openapi_schema : Yojson.Safe.t

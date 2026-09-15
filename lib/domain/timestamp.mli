(** RFC 3339 timestamps on the wire, [Ptime.t] in records.

    A domain record that declares a field as [Timestamp.t] derives a [string] schema
    with the [date-time] format and an RFC 3339 codec, so the record holds the domain's
    [Ptime.t] directly and the format is documented without an attribute. *)

type t = Ptime.t

val to_string : t -> string
(** UTC with microsecond precision, for example [1970-01-01T00:00:00.000000-00:00]. *)

val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result
val t_openapi_schema : Yojson.Safe.t

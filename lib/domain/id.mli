(** Integer identifiers on the wire, [int64] in records.

    Database identifiers are 64-bit and can exceed JavaScript's safe integer range, so
    they cross the wire as strings. A domain record that declares a field as [Id.t]
    derives a [string] schema and codec for it, so the field holds the domain's [int64]
    directly and the generated TypeScript client uses [string]. *)

type t = int64

val of_int64 : int64 -> t
val to_int64 : t -> int64
val to_string : t -> string
val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result
val t_openapi_schema : Yojson.Safe.t

(** Integer identifiers on the wire, [int64] in records.

    Database identifiers are 64-bit and can exceed JavaScript's safe integer range, so
    they cross the wire as strings. Declared as [Id.t] in a DTO record, the derivers
    pick up {!to_yojson}, {!of_yojson}, and {!t_openapi_schema}, so the field holds the
    domain's [int64] directly and the generated TypeScript client uses [string]. *)

type t = int64

val of_int64 : int64 -> t
val to_int64 : t -> int64
val to_string : t -> string
val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result
val t_openapi_schema : Yojson.Safe.t

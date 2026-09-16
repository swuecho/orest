(** Scalar wire codecs: one string in, one typed value and an OpenAPI schema out.

    The same codec drives path parameters ({!val:Route.param}) and query/header
    {!Request_decoder} values, so a parameter's parsing and its documented shape are
    defined together and cannot drift. *)

type 'a t

val make : schema:Yojson.Safe.t -> (string -> ('a, string) result) -> 'a t
val string : string t
val nonempty_string : string t
val int : int t
val int32 : int32 t
val int64 : int64 t

val id : int64 t
(** An integer identifier serialized as a string, so it stays exact in JSON clients that
    cannot represent large 64-bit integers. *)

val float : float t

val bool : bool t
(** Accepts [true]/[false] and [1]/[0], case-insensitively. *)

val uuid : string t
(** A canonical UUID, lowercased, with [format: uuid]. *)

val date : Ptime.t t
(** A [YYYY-MM-DD] date at midnight UTC, with [format: date]. *)

val date_time : Ptime.t t
(** An RFC 3339 timestamp, with [format: date-time]. *)

val enumeration : (string * 'a) list -> 'a t
(** [enumeration [("draft", Draft); ("published", Published)]] parses one of the listed
    wire strings and documents the allowed values as an [enum]. *)

val or_else : 'a t -> 'a t -> 'a t
(** [or_else left right] parses with [left], falling back to [right], and documents both
    as an [anyOf]. *)

val parse : 'a t -> string -> ('a, string) result
val schema : 'a t -> Yojson.Safe.t
val map : ('a -> 'b) -> 'a t -> 'b t

val refine : ('a -> ('b, string) result) -> 'a t -> 'b t
(** [refine parse codec] parses with [codec] and then applies a fallible [parse] to the
    result, keeping [codec]'s schema. Opaque domain types are built from the primitive
    codecs this way: [refine Tag_name.parse string] or [refine Limit.of_int32 int32]. *)

val brand : component:string -> 'a t -> 'a t
(** [brand ~component codec] documents the same wire form as a named component marked as
    a brand, so a generated client uses a distinct nominal type for it. Ids are branded
    this way: [brand ~component:"ProjectId" id] makes a [ProjectId] that cannot be
    passed where a [UserId] is expected. Parsing is unchanged. *)

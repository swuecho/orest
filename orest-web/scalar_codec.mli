(** Scalar wire codecs: parse a string, print it back, and document it in OpenAPI.

    The same codec drives path parameters ({!val:Route.param}) and query/header
    {!Request_decoder} values, so a parameter's parsing and its documented shape are
    defined together and cannot drift. Every codec also prints, so a client can render
    the value a server parses. The law each codec keeps is that [print] is a right
    inverse of [parse] on every value [parse] produces: [parse c s = Ok v] implies
    [parse c (print c v) = Ok v]. *)

type 'a t

val make :
  schema:Yojson.Safe.t ->
  parse:(string -> ('a, string) result) ->
  print:('a -> string) ->
  'a t

val string : string t
val nonempty_string : string t
val int : int t
val int32 : int32 t
val int64 : int64 t

val id : int64 t
(** An integer identifier serialized as a string, so it stays exact in JSON clients that
    cannot represent large 64-bit integers. *)

val float : float t
(** Prints the shortest of 15 or 17 significant digits that parses back exactly. *)

val bool : bool t
(** Accepts [true]/[false] and [1]/[0], case-insensitively. *)

val uuid : string t
(** A canonical UUID, lowercased, with [format: uuid]. *)

val date : Ptime.t t
(** A [YYYY-MM-DD] date at midnight UTC, with [format: date]. *)

val date_time : Ptime.t t
(** An RFC 3339 timestamp, with [format: date-time]. Prints in UTC ([Z]) with the fewest
    fractional digits (0, 3, 6, 9, or 12) that keep the instant exact. *)

val enumeration : print:('a -> string) -> 'a list -> 'a t
(** [enumeration ~print:Kind.to_string [Draft; Published]] parses the wire name [print]
    gives each listed value and documents those names as an [enum]. [print] is an
    ordinary function, so the compiler checks that it names every constructor; a value
    left out of the list is printed but not parsed. Raises [Invalid_argument] if two
    values print the same name. *)

val or_else : 'a t -> 'a t -> 'a t
(** [or_else left right] parses with [left], falling back to [right], and documents both
    as an [anyOf]. It prints with [left], so the law holds when [left] parses back its
    own printing of every value [right] produces. *)

val parse : 'a t -> string -> ('a, string) result
val print : 'a t -> 'a -> string
val schema : 'a t -> Yojson.Safe.t

val map : ('a -> 'b) -> ('b -> 'a) -> 'a t -> 'b t
(** [map decode encode codec] converts after parsing with [decode] and before printing
    with [encode], keeping [codec]'s schema:
    [map Entry_id.of_int64 Entry_id.to_int64 id]. *)

val refine : ('a -> ('b, string) result) -> ('b -> 'a) -> 'a t -> 'b t
(** [refine parse unparse codec] parses with [codec] and then applies a fallible [parse]
    to the result, keeping [codec]'s schema; [unparse] is its inverse for printing.
    Opaque domain types are built from the primitive codecs this way:
    [refine Tag_name.parse Tag_name.to_string string] or
    [refine Limit.of_int32 Limit.to_int32 int32]. *)

val brand : component:string -> 'a t -> 'a t
(** [brand ~component codec] documents the same wire form as a named component flagged
    as an identifier kind, so a client can distinguish a [ProjectId] from a [UserId].
    Ids are branded this way: [brand ~component:"ProjectId" id]. Parsing is unchanged.
*)

val branded_id :
  component:string -> of_int64:(int64 -> 'a) -> to_int64:('a -> int64) -> 'a t
(** [branded_id ~component ~of_int64 ~to_int64] is
    [map of_int64 to_int64 (brand ~component id)]: an integer identifier serialized as a
    string, documented as a branded [component], and projected to and from an opaque id
    type. *)

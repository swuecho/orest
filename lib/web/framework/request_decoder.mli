(** Typed request extraction paired with OpenAPI parameter metadata.

    A [Codec] parses one wire value; the decoders below compose those codecs into a
    request's query and header inputs. Path parameters use the same codecs through
    {!Route.param}. *)

module Codec : sig
  type 'a t

  val make : schema:Yojson.Safe.t -> (string -> ('a, string) result) -> 'a t
  val string : string t
  val nonempty_string : string t
  val int : int t
  val int32 : int32 t
  val int64 : int64 t

  val id : int64 t
  (** An integer identifier serialized as a string, so it stays exact in JSON clients
      that cannot represent large 64-bit integers. *)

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
  (** [enumeration [("draft", Draft); ("published", Published)]] parses one of the
      listed wire strings and documents the allowed values as an [enum]. *)

  val or_else : 'a t -> 'a t -> 'a t
  (** [or_else left right] parses with [left], falling back to [right], and documents
      both as an [anyOf]. *)

  val parse : 'a t -> string -> ('a, string) result
  val schema : 'a t -> Yojson.Safe.t
  val map : ('a -> 'b) -> 'a t -> 'b t

  val refine : ('a -> ('b, string) result) -> 'a t -> 'b t
  (** [refine parse codec] parses with [codec] and then applies a fallible [parse] to
      the result, keeping [codec]'s schema. Opaque domain types are built from the
      primitive codecs this way: [refine Tag_name.parse string] or
      [refine Limit.of_int32 int32]. *)
end

type 'a t

val parameters : 'a t -> Api_contract.parameter list

val decode : 'a t -> Dream.request -> ('a, App_error.t) result
(** [decode decoder request] synchronously extracts and validates request metadata.
    Reading a request body and performing authentication remain asynchronous endpoint
    concerns. *)

val succeed : 'a -> 'a t
(** [succeed value] describes a request with no path or query inputs. *)

val required_query : ?description:string -> name:string -> 'a Codec.t -> 'a t
val optional_query : ?description:string -> name:string -> 'a Codec.t -> 'a option t
val repeated_query : ?description:string -> name:string -> 'a Codec.t -> 'a list t
val required_header : ?description:string -> name:string -> 'a Codec.t -> 'a t
val optional_header : ?description:string -> name:string -> 'a Codec.t -> 'a option t
val map : ('a -> 'b) -> 'a t -> 'b t

val default : 'a -> 'a option t -> 'a t
(** [default fallback decoder] supplies [fallback] when [decoder] yields [None]. The
    parameter stays optional in the OpenAPI document. *)

val validate : ('a -> 'b Validation.t) -> 'a t -> 'b t

(** Independent decoders combined with [and+] are all evaluated. Validation errors are
    accumulated in declaration order. *)
module Syntax : sig
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end

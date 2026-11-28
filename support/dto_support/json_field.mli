(** A JSON object field that may be absent, explicitly [null], or present.

    PATCH-style requests distinguish "leave unchanged" (absent) from "clear" (null) from
    "set" (a value). A derived [option] collapses the first two, so a field with these
    three states is declared as ['a t] with a default of [Absent]:

    {[
    type update = { bio : Json_field.String.t [@default Json_field.Absent] }
    [@@deriving of_yojson, openapi_schema]
    ]} *)

type 'a t = Absent | Null | Value of 'a

val of_yojson :
  (Yojson.Safe.t -> ('a, string) result) -> Yojson.Safe.t -> ('a t, string) result
(** [null] decodes to [Null]; anything else goes through the element decoder. [Absent]
    is never produced by decoding; it is the field's default. *)

val to_yojson : ('a -> Yojson.Safe.t) -> 'a t -> Yojson.Safe.t
(** [Value v] encodes through the element encoder and [Null] as [null]. A record field
    declared with [[@default Json_field.Absent]] omits [Absent] before this is called,
    so an absent field stays absent on the wire. *)

val openapi_schema : Yojson.Safe.t -> Yojson.Safe.t
(** The nullable form of the element schema. *)

val map : ('a -> 'b) -> 'a t -> 'b t

val traverse : ('a -> ('b, 'e) result) -> 'a t -> ('b t, 'e) result
(** [traverse f field] applies [f] when [field] is [Value v], leaving [Absent] and
    [Null] unchanged. *)

val to_option : 'a t -> 'a option option
(** [Absent] is [None]; [Null] is [Some None]; [Value v] is [Some (Some v)]. *)

val present_of_yojson :
  (Yojson.Safe.t -> ('a, string) result) -> Yojson.Safe.t -> ('a option, string) result
(** Decoder for a generated non-nullable patch field. Omission is supplied by the record
    default [None]; explicit null is rejected and a value becomes [Some]. *)

val present_to_yojson : ('a -> Yojson.Safe.t) -> 'a option -> Yojson.Safe.t
(** Encoder for a generated non-nullable patch field. The record default [None] omits
    the field before this is called; [Some v] encodes [v]. *)

(** [string t], ready for the derivers: [Json_field.String.t] in a record field. *)
module String : sig
  type nonrec t = string t

  val of_yojson : Yojson.Safe.t -> (t, string) result
  val to_yojson : t -> Yojson.Safe.t
  val t_openapi_schema : Yojson.Safe.t
end

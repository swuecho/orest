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

val openapi_schema : Yojson.Safe.t -> Yojson.Safe.t
(** The nullable form of the element schema. *)

val map : ('a -> 'b) -> 'a t -> 'b t

val to_option : 'a t -> 'a option option
(** [Absent] is [None]; [Null] is [Some None]; [Value v] is [Some (Some v)]. *)

val present_of_yojson :
  (Yojson.Safe.t -> ('a, string) result) -> Yojson.Safe.t -> ('a option, string) result
(** Decoder for a generated non-nullable patch field. Omission is supplied by the record
    default [None]; explicit null is rejected and a value becomes [Some]. *)

(** [string t], ready for the derivers: [Json_field.String.t] in a record field. *)
module String : sig
  type nonrec t = string t

  val of_yojson : Yojson.Safe.t -> (t, string) result
  val t_openapi_schema : Yojson.Safe.t
end

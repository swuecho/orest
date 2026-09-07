(** Assertions over in-process HTTP replies, independent of a test runner. Failures
    raise [Failure] with a diagnostic including the response body. *)

val status : int -> Http_harness.reply -> unit

val json : Yojson.Safe.t -> Http_harness.reply -> unit
(** Compare complete JSON values, ignoring object-key order but preserving array order
    and numeric representation. Reports the first difference as a JSON Pointer ([$]
    denotes the root), including missing or unexpected fields. *)

val header : name:string -> string -> Http_harness.reply -> unit
(** Header names are case-insensitive; values are exact. Succeeds if any occurrence
    matches, supporting repeated headers without joining their values. *)

val no_header : name:string -> Http_harness.reply -> unit

type validation_format =
  | Details
  | Field_map
      (** [Details]: [{"details":[{"field":"name","message":"invalid"}]}]. [Field_map]:
          [{"errors":{"name":["invalid"]}}], as used by RealWorld. *)

val validation :
  ?format:validation_format -> field:string -> string -> Http_harness.reply -> unit
(** Assert that a field has the expected message. Defaults to [Details]. Other fields
    and messages are allowed. Does not assert HTTP status. *)

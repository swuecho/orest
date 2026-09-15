(** Wire codecs for the domain's opaque value types.

    The [openapi_schema] and [ppx_deriving_yojson] derivers resolve a field's codec from
    the field type's name, so each domain value module exposes [to_yojson], [of_yojson],
    and [t_openapi_schema]. These functors generate those three names, so a value module
    declares its wire form with one [include]. *)

module type Int_id_spec = sig
  type t

  val component : string
  val to_int64 : t -> int64
  val of_int64 : int64 -> t
end

(** An opaque identifier that is an [int64] in the domain and a branded string on the
    wire, such as [Team_id] or [Project_id]. *)
module Int_id (M : Int_id_spec) : sig
  val to_yojson : M.t -> Yojson.Safe.t
  val of_yojson : Yojson.Safe.t -> (M.t, string) result
  val t_openapi_schema : Yojson.Safe.t
end

module type String_value_spec = sig
  type t

  val to_string : t -> string
  val parse : string -> (t, string) result
end

(** A validated string value that is a plain string on the wire, such as a slug or a
    name. *)
module String_value (M : String_value_spec) : sig
  val to_yojson : M.t -> Yojson.Safe.t
  val of_yojson : Yojson.Safe.t -> (M.t, string) result
  val t_openapi_schema : Yojson.Safe.t
end

module type String_enum_spec = sig
  type t

  val all : t list
  val to_string : t -> string
  val of_string : string -> (t, string) result
end

(** A closed set that is a string with a documented [enum], such as an entry's kind. *)
module String_enum (M : String_enum_spec) : sig
  val to_yojson : M.t -> Yojson.Safe.t
  val of_yojson : Yojson.Safe.t -> (M.t, string) result
  val t_openapi_schema : Yojson.Safe.t
end

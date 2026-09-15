module type Int_id_spec = sig
  type t

  val component : string
  val to_int64 : t -> int64
  val of_int64 : int64 -> t
end

module Int_id (M : Int_id_spec) = struct
  let to_yojson value = Id.to_yojson (M.to_int64 value)
  let of_yojson json = Result.map M.of_int64 (Id.of_yojson json)
  let t_openapi_schema = Openapi_schema_runtime.brand M.component Id.t_openapi_schema
end

module type String_value_spec = sig
  type t

  val to_string : t -> string
  val parse : string -> (t, string) result
end

module String_value (M : String_value_spec) = struct
  let to_yojson value = `String (M.to_string value)

  let of_yojson = function
    | `String value -> M.parse value
    | _ -> Error "expected a string"

  let t_openapi_schema = `Assoc [ ("type", `String "string") ]
end

module type String_enum_spec = sig
  type t

  val all : t list
  val to_string : t -> string
  val of_string : string -> (t, string) result
end

module String_enum (M : String_enum_spec) = struct
  let to_yojson value = `String (M.to_string value)

  let of_yojson = function
    | `String value -> M.of_string value
    | _ -> Error "expected a string"

  let t_openapi_schema =
    `Assoc
      [
        ("type", `String "string");
        ("enum", `List (List.map (fun value -> `String (M.to_string value)) M.all));
      ]
end

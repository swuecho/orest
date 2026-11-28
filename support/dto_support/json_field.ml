type 'a t = Absent | Null | Value of 'a

let of_yojson decode = function
  | `Null -> Ok Null
  | json -> Result.map (fun value -> Value value) (decode json)

(* [Absent] is the field's default, so a deriving record omits it before this runs;
   rendering it as [null] only matters for a value encoded outside a record. *)
let to_yojson encode = function Absent | Null -> `Null | Value value -> encode value
let openapi_schema schema = Openapi_schema_runtime.nullable schema
let map f = function Absent -> Absent | Null -> Null | Value value -> Value (f value)

let traverse f = function
  | Absent -> Ok Absent
  | Null -> Ok Null
  | Value value -> Result.map (fun value -> Value value) (f value)

let to_option = function
  | Absent -> None
  | Null -> Some None
  | Value value -> Some (Some value)

module String = struct
  type nonrec t = string t

  let of_yojson =
    of_yojson (function
      | `String value -> Ok value
      | _ -> Error "expected a string or null")

  let to_yojson = to_yojson (fun value -> `String value)
  let t_openapi_schema = openapi_schema (`Assoc [ ("type", `String "string") ])
end

let present_of_yojson decode = function
  | `Null -> Error "field cannot be null"
  | json -> Result.map Option.some (decode json)

let present_to_yojson encode = function None -> `Null | Some value -> encode value

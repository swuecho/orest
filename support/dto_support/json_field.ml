type 'a t = Absent | Null | Value of 'a

let of_yojson decode = function
  | `Null -> Ok Null
  | json -> Result.map (fun value -> Value value) (decode json)

let openapi_schema schema = Openapi_schema_runtime.nullable schema
let map f = function Absent -> Absent | Null -> Null | Value value -> Value (f value)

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

  let t_openapi_schema = openapi_schema (`Assoc [ ("type", `String "string") ])
end

let present_of_yojson decode = function
  | `Null -> Error "field cannot be null"
  | json -> Result.map Option.some (decode json)

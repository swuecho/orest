type t = int64

let of_int64 value = value
let to_int64 value = value
let to_string value = Int64.to_string value
let to_yojson value = `String (Int64.to_string value)

(* Accept the JSON number forms too, so a client that still sends a bare integer is
   decoded, while the server always emits a string. *)
let of_yojson = function
  | `String value -> (
      match Int64.of_string_opt (String.trim value) with
      | Some value -> Ok value
      | None -> Error "expected an integer string")
  | `Int value -> Ok (Int64.of_int value)
  | `Intlit value -> (
      match Int64.of_string_opt value with
      | Some value -> Ok value
      | None -> Error "expected an integer string")
  | _ -> Error "expected an integer string"

let t_openapi_schema = `Assoc [ ("type", `String "string") ]

type t = string

let parse value =
  let value = String.trim value in
  if value = "" then Error "can't be blank" else Ok value

let to_string value = value

(* Wire codec: a plain string on the wire. *)
let to_yojson value = `String (to_string value)
let of_yojson = function `String value -> parse value | _ -> Error "expected a string"
let t_openapi_schema = `Assoc [ ("type", `String "string") ]

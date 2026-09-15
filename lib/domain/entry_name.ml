type t = string

let allowed = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '_' | '-' -> true
  | _ -> false

let parse value =
  let value = String.trim value in
  if value = "" then Error "can't be blank"
  else if String.length value > 128 then Error "is too long (maximum is 128 characters)"
  else if not (String.for_all allowed value) then
    Error "may only contain letters, digits, '.', '_', and '-'"
  else Ok value

let to_string value = value
let compare = String.compare
let equal = String.equal

(* Wire codec: a plain string on the wire. *)
let to_yojson value = `String (to_string value)
let of_yojson = function `String value -> parse value | _ -> Error "expected a string"
let t_openapi_schema = `Assoc [ ("type", `String "string") ]

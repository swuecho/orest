type t = string

let allowed = function 'a' .. 'z' | '0' .. '9' | '-' -> true | _ -> false

let parse value =
  let value = String.lowercase_ascii (String.trim value) in
  if value = "" then Error "can't be blank"
  else if String.length value > 48 then Error "is too long (maximum is 48 characters)"
  else if not (String.for_all allowed value) then
    Error "may only contain lowercase letters, digits, and '-'"
  else Ok value

let to_string value = value
let compare = String.compare
let equal = String.equal

(* Wire codec: a slug is a plain string on the wire, without its own named component. *)
let to_yojson value = `String (to_string value)
let of_yojson = function `String value -> parse value | _ -> Error "expected a string"
let t_openapi_schema = `Assoc [ ("type", `String "string") ]

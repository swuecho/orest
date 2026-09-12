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

type t = string

let allowed = function 'a' .. 'z' | '0' .. '9' | '.' | '_' | '-' -> true | _ -> false

let parse value =
  let value = String.lowercase_ascii (String.trim value) in
  if value = "" then Error "can't be blank"
  else if String.length value > 64 then Error "is too long (maximum is 64 characters)"
  else if not (String.for_all allowed value) then
    Error "may only contain letters, digits, '.', '_', and '-'"
  else Ok value

let to_string value = value
let compare = String.compare
let equal = String.equal

include Wire.String_value (struct
  type nonrec t = t

  let to_string = to_string
  let parse = parse
end)

type t = string

let parse value =
  if value = "" then Error "can't be blank"
  else if String.length value < 8 then Error "is too short (minimum is 8 characters)"
  else Ok value

let to_string value = value

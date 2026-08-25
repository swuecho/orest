type t = string

let parse value =
  let value = String.trim value in
  if value = "" then Error "can't be blank" else Ok value

let compare = String.compare
let to_string value = value

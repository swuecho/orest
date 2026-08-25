type t = string

let parse value = if value = "" then Error "can't be blank" else Ok value
let to_string value = value

type t = string

let parse value =
  let value = String.trim value in
  let valid =
    match String.index_opt value '@' with
    | Some index -> index > 0 && index < String.length value - 1
    | None -> false
  in
  if value = "" then Error "can't be blank"
  else if not valid then Error "is invalid"
  else Ok value

let to_string value = value

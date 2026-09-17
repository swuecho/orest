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

(* Wire codec: a plain string on the wire. *)
include Wire.String_value (struct
  type nonrec t = t

  let to_string = to_string
  let parse = parse
end)

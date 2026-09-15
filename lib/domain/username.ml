type t = string

let parse value =
  let value = String.trim value in
  if value = "" then Error "can't be blank" else Ok value

let to_string value = value

(* Wire codec: a plain string on the wire. *)
include Wire.String_value (struct
  type nonrec t = t

  let to_string = to_string
  let parse = parse
end)

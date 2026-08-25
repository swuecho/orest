module type Rules = sig
  val trim : bool
  val minimum_length : int
end

module Make (Rules : Rules) = struct
  type t = string

  let parse value =
    let value = if Rules.trim then String.trim value else value in
    if value = "" then Error "can't be blank"
    else if String.length value < Rules.minimum_length then
      Error
        (Printf.sprintf "is too short (minimum is %d characters)" Rules.minimum_length)
    else Ok value

  let compare = String.compare
  let to_string value = value
end

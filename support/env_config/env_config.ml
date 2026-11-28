type error = { variable : string; message : string }
type lookup = string -> string option
type 'a t = lookup -> ('a, error list) result

let return value _lookup = Ok value

let variable name ~default parse lookup =
  let value = Option.value (lookup name) ~default in
  parse value |> Result.map_error (fun message -> [ { variable = name; message } ])

let required name parse lookup =
  match lookup name with
  | None -> Error [ { variable = name; message = "is required" } ]
  | Some value ->
      parse value |> Result.map_error (fun message -> [ { variable = name; message } ])

let string name ~default = variable name ~default Result.ok
let map f specification lookup = Result.map f (specification lookup)

let both left right lookup =
  match (left lookup, right lookup) with
  | Ok left, Ok right -> Ok (left, right)
  | Error left, Error right -> Error (left @ right)
  | Error errors, Ok _ | Ok _, Error errors -> Error errors

let load specification lookup = specification lookup
let error_message error = Printf.sprintf "%s %s" error.variable error.message

module Syntax = struct
  let ( let+ ) specification f = map f specification
  let ( and+ ) = both
end

module Parse = struct
  let int value =
    match int_of_string_opt value with
    | Some value -> Ok value
    | None -> Error "must be an integer"

  let positive_int value =
    match int_of_string_opt value with
    | Some count when count > 0 -> Ok count
    | _ -> Error "must be a positive integer"

  let positive_float value =
    match float_of_string_opt value with
    | Some number when number > 0. -> Ok number
    | _ -> Error "must be a positive number"

  let port value =
    match int_of_string_opt value with
    | Some port when port > 0 && port <= 65_535 -> Ok port
    | _ -> Error "must be an integer between 1 and 65535"

  let bool value =
    match String.lowercase_ascii (String.trim value) with
    | "true" | "yes" | "1" -> Ok true
    | "false" | "no" | "0" -> Ok false
    | _ -> Error "must be true or false"

  let comma_separated value =
    Ok
      (value |> String.split_on_char ',' |> List.map String.trim
      |> List.filter (fun item -> not (String.equal item "")))
end

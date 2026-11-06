type error = { field : string; message : string }
type errors = error list
type 'a t = ('a, errors) result

let valid value = Ok value
let invalid field message = Error [ { field; message } ]

let require_any ~field values =
  if List.exists Fun.id values then Ok ()
  else invalid field "must contain at least one field"

let string ?(trim = true) ~field checks value =
  let value = if trim then String.trim value else value in
  let errors =
    List.filter_map
      (fun (predicate, message) ->
        if predicate value then None else Some { field; message })
      checks
  in
  if errors = [] then Ok value else Error errors

let optional validator = function
  | None -> Ok None
  | Some value ->
      let open Result.Syntax in
      let+ value = validator value in
      Some value

let nonempty value = value <> ""
let minimum_length length value = String.length value >= length
let maximum_length length value = String.length value <= length

let parsed ~field parse value =
  let open Result.Syntax in
  let+ value =
    parse value |> Result.map_error (fun message -> [ { field; message } ])
  in
  value

let optional_parsed ~field parse = optional (parsed ~field parse)

let traverse f values =
  let open Result.Syntax in
  let rec loop decoded = function
    | [] -> Ok (List.rev decoded)
    | value :: rest ->
        let* value = f value in
        loop (value :: decoded) rest
  in
  loop [] values

let parsed_list ~field parse values =
  List.mapi (fun index value -> (index, value)) values
  |> traverse (fun (index, value) ->
      parsed ~field:(Printf.sprintf "%s[%d]" field index) parse value)

module Syntax = struct
  let ( let+ ) result f = Result.map f result

  let ( and+ ) left right =
    match (left, right) with
    | Ok left, Ok right -> Ok (left, right)
    | Error left, Error right -> Error (left @ right)
    | Error errors, Ok _ | Ok _, Error errors -> Error errors
end

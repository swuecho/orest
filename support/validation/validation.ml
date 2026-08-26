type error = { field : string; message : string }
type errors = error list
type 'a t = ('a, errors) result

let valid value = Ok value
let invalid field message = Error [ { field; message } ]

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
  | Some value -> Result.map Option.some (validator value)

let nonempty value = value <> ""
let minimum_length length value = String.length value >= length
let maximum_length length value = String.length value <= length

let parsed ~field parse value =
  match parse value with Ok value -> Ok value | Error message -> invalid field message

let optional_parsed ~field parse = optional (parsed ~field parse)

let parsed_list ~field parse values =
  let rec loop index parsed_values = function
    | [] -> Ok (List.rev parsed_values)
    | value :: rest -> (
        match parsed ~field:(Printf.sprintf "%s[%d]" field index) parse value with
        | Ok value -> loop (index + 1) (value :: parsed_values) rest
        | Error _ as error -> error)
  in
  loop 0 [] values

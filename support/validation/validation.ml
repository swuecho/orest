type error = { field : string; message : string }
type errors = error list
type 'a t = ('a, errors) result

let valid value = Ok value
let invalid field message = Error [ { field; message } ]

let map function_ = function
  | Ok value -> Ok (function_ value)
  | Error errors -> Error errors

let apply function_result value_result =
  match (function_result, value_result) with
  | Ok function_, Ok value -> Ok (function_ value)
  | Error left, Error right -> Error (left @ right)
  | Error errors, _ | _, Error errors -> Error errors

let map2 function_ left right = apply (map function_ left) right
let map3 function_ first second third = apply (map2 function_ first second) third

let all results =
  List.fold_right
    (fun result accumulated -> map2 List.cons result accumulated)
    results (valid [])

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
  | Some value -> map Option.some (validator value)

let nonempty value = value <> ""
let minimum_length length value = String.length value >= length
let maximum_length length value = String.length value <= length

let parsed ~field parse value =
  match parse value with Ok value -> Ok value | Error message -> invalid field message

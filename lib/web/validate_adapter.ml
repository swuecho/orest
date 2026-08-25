let parameter name parameters =
  Option.value ~default:"" (List.assoc_opt name parameters)

let message code parameters =
  match code with
  | "blank" -> "can't be blank"
  | "min_length" ->
      Printf.sprintf "is too short (minimum is %s characters)"
        (parameter "threshold" parameters)
  | "max_length" ->
      Printf.sprintf "is too long (maximum is %s characters)"
        (parameter "threshold" parameters)
  | "invalid_email" -> "is invalid"
  | code -> code

let rec flatten path = function
  | Validate.BaseError { code; params } ->
      [ { Validation.field = path; message = message code params } ]
  | Validate.KeyedError errors ->
      List.concat_map
        (fun (key, errors) ->
          let path = if path = "" then key else path ^ "." ^ key in
          List.concat_map (flatten path) errors)
        errors
  | Validate.IterableError errors ->
      List.concat_map
        (fun (index, errors) ->
          let path = Printf.sprintf "%s[%d]" path index in
          List.concat_map (flatten path) errors)
        errors
  | Validate.GroupError errors -> List.concat_map (flatten path) errors

let result value = Result.map_error (flatten "") value

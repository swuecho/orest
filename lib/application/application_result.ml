let require resource = function
  | Some value -> Ok value
  | None -> Error (App_error.Not_found resource)

let required ~resource operation =
  App_effect.bind operation (fun found -> App_effect.of_result (require resource found))

let sq x = x * x;;

print_endline "acd";;
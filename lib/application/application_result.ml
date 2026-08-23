let require resource = function
  | Some value -> Ok value
  | None -> Error (App_error.Not_found resource)

let required ~resource operation =
  Lwt_result.bind operation (fun found ->
    Lwt.return (require resource found))

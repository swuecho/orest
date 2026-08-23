let require resource = function
  | Some value -> Ok value
  | None -> Error (App_error.Not_found resource)

let repository operation =
  Lwt_result.map_error
    (fun (Repository_error.Failure details) ->
      App_error.Repository_failure details)
    operation

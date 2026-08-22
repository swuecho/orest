let require resource = function
  | Some value -> Ok value
  | None -> Error (App_error.Not_found resource)

let repository operation =
  Lwt.map
    (Result.map_error (fun (Repository_error.Failure details) ->
         App_error.Repository_failure details))
    operation

let bind_lwt result function_ =
  match result with
  | Error error -> Lwt.return (Error error)
  | Ok value -> function_ value

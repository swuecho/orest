let require resource = function
  | Some value -> Ok value
  | None -> Error (App_error.Not_found resource)

let bind_lwt result function_ =
  match result with
  | Error error -> Lwt.return (Error error)
  | Ok value -> function_ value

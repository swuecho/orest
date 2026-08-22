open Lwt.Syntax

let json ?(status = `OK) value =
  Dream.json ~status (Yojson.Safe.to_string value)

let error ?(status = `Bad_Request) message =
  json ~status (`Assoc [ ("error", `String message) ])

let database_error request db_error =
  Dream.error (fun log ->
      log ~request "Database operation failed: %s" (Caqti_error.show db_error));
  error ~status:`Internal_Server_Error "internal server error"

let decode_body decoder request =
  let* body = Dream.body request in
  try
    Yojson.Safe.from_string body |> decoder |> Lwt.return
  with Yojson.Json_error message -> Lwt.return (Error message)

open Lwt.Syntax

let json ?(status = `OK) value =
  Dream.json ~status (Yojson.Safe.to_string value)

let error ?(status = `Bad_Request) message =
  json ~status (`Assoc [ ("error", `String message) ])

let unprocessable_entity = Dream.int_to_status 422

let respond_error request = function
  | App_error.Invalid_request message -> error message
  | App_error.Invalid_input errors ->
      let message =
        errors
        |> List.map (fun ({ Validation.field; message } : Validation.error) -> field ^ " " ^ message)
        |> String.concat ", "
      in
      error ~status:unprocessable_entity message
  | App_error.Missing_token -> error ~status:`Unauthorized "token is missing"
  | App_error.Unauthorized -> error ~status:`Unauthorized "unauthorized"
  | App_error.Invalid_credentials -> error ~status:`Unauthorized "invalid credentials"
  | App_error.Forbidden resource -> error ~status:`Forbidden (resource ^ " forbidden")
  | App_error.Conflict resource -> error ~status:`Conflict (resource ^ " conflict")
  | App_error.Not_found message -> error ~status:`Not_Found message
  | App_error.Repository_failure details ->
      Dream.error (fun log ->
          log ~request "Database operation failed: %s" details);
      error ~status:`Internal_Server_Error "internal server error"

let decode_body decoder request =
  let* body = Dream.body request in
  try
    Yojson.Safe.from_string body
    |> decoder
    |> Result.map_error (fun message -> App_error.Invalid_request message)
    |> Lwt.return
  with Yojson.Json_error message ->
    Lwt.return (Error (App_error.Invalid_request message))

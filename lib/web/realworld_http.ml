let error_json key message =
  `Assoc [ ("errors", `Assoc [ (key, `List [ `String message ]) ]) ]

let validation_errors_json errors =
  let add fields ({ Validation.field; message } : Validation.error) =
    let messages =
      match List.assoc_opt field fields with
      | Some (`List values) -> `List (values @ [ `String message ])
      | _ -> `List [ `String message ]
    in
    (field, messages) :: List.remove_assoc field fields
  in
  `Assoc [ ("errors", `Assoc (List.fold_left add [] errors |> List.rev)) ]

let unprocessable_entity = Dream.int_to_status 422

let respond_error request = function
  | App_error.Invalid_request message -> Http.json ~status:unprocessable_entity (error_json "body" message)
  | App_error.Validation (field, message) -> Http.json ~status:unprocessable_entity (error_json field message)
  | App_error.Validation_errors errors ->
      Http.json ~status:unprocessable_entity (validation_errors_json errors)
  | App_error.Missing_token -> Http.json ~status:`Unauthorized (error_json "token" "is missing")
  | App_error.Unauthorized -> Http.json ~status:`Unauthorized (error_json "token" "is invalid or missing")
  | App_error.Invalid_credentials -> Http.json ~status:`Unauthorized (error_json "credentials" "invalid")
  | App_error.Forbidden resource -> Http.json ~status:`Forbidden (error_json resource "forbidden")
  | App_error.Conflict resource -> Http.json ~status:`Conflict (error_json resource "has already been taken")
  | App_error.Not_found resource -> Http.json ~status:`Not_Found (error_json resource "not found")
  | App_error.Repository_failure details ->
      Dream.error (fun log -> log ~request "RealWorld database operation failed: %s" details);
      Http.json ~status:`Internal_Server_Error (error_json "server" "internal server error")

let token request =
  match Dream.header request "Authorization" with
  | Some value when String.length value > 6 && String.sub value 0 6 = "Token " ->
      Some (String.sub value 6 (String.length value - 6))
  | _ -> None

let optional_user service request =
  match token request with
  | None -> Lwt.return (Ok None)
  | Some token -> service.Realworld_service.authenticate token |> Lwt.map (Result.map Option.some)

let required_user service request =
  match token request with
  | None -> Lwt.return (Error App_error.Missing_token)
  | Some token -> service.Realworld_service.authenticate token

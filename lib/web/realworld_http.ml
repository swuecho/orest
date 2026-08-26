let unprocessable_entity = Dream.int_to_status 422
let error_json = Realworld_error_dto.one

let infrastructure_status = function
  | App_error.Unavailable | App_error.Timeout -> `Service_Unavailable
  | App_error.Constraint_violation _ | App_error.Unexpected -> `Internal_Server_Error

let log_infrastructure_failure request (failure : App_error.infrastructure_failure) =
  Dream.error (fun log ->
      log ~request "%s operation %s failed (%s): %s" failure.component failure.operation
        (App_error.infrastructure_kind_name failure.kind)
        failure.diagnostic)

let respond_error request = function
  | App_error.Invalid_input errors ->
      Http.json ~status:unprocessable_entity (Realworld_error_dto.validation errors)
  | App_error.Missing_token ->
      Http.json ~status:`Unauthorized (error_json "token" "is missing")
  | App_error.Unauthorized ->
      Http.json ~status:`Unauthorized (error_json "token" "is invalid or missing")
  | App_error.Invalid_credentials ->
      Http.json ~status:`Unauthorized (error_json "credentials" "invalid")
  | App_error.Forbidden resource ->
      Http.json ~status:`Forbidden (error_json resource "forbidden")
  | App_error.Conflict resource ->
      Http.json ~status:`Conflict (error_json resource "has already been taken")
  | App_error.Not_found resource ->
      Http.json ~status:`Not_Found (error_json resource "not found")
  | App_error.Infrastructure_failure failure ->
      log_infrastructure_failure request failure;
      Http.json
        ~status:(infrastructure_status failure.kind)
        (error_json "server" "internal server error")

let respond_request_error _request = function
  | Request_error.Malformed_body message ->
      Http.json ~status:unprocessable_entity (error_json "body" message)
  | Request_error.Payload_too_large ->
      Http.json ~status:`Payload_Too_Large (error_json "body" "is too large")
  | Request_error.Unsupported_media_type ->
      Http.json ~status:`Unsupported_Media_Type
        (error_json "contentType" "must be application/json")

let token request =
  match Dream.header request "Authorization" with
  | Some value when String.length value > 6 && String.sub value 0 6 = "Token " ->
      Some (String.sub value 6 (String.length value - 6))
  | _ -> None

let optional_user authenticate request =
  match token request with
  | None -> Lwt.return (Ok None)
  | Some token -> authenticate token |> Lwt_result.map Option.some

let required_user authenticate request =
  match token request with
  | None -> Lwt.return (Error App_error.Missing_token)
  | Some token -> authenticate token

let validation result = result |> Result.map_error App_error.invalid_input |> Lwt.return

let path name parse request =
  Dream.param request name |> parse
  |> Result.map_error (App_error.invalid name)
  |> Lwt.return

let int64_path name request =
  match Int64.of_string_opt (Dream.param request name) with
  | Some value -> Lwt_result.return value
  | None -> Lwt_result.fail (App_error.invalid name "is invalid")

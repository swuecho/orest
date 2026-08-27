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

let application_error = function
  | Use_case_error.Not_found resource -> App_error.Not_found resource
  | Use_case_error.Forbidden resource -> App_error.Forbidden resource
  | Use_case_error.Conflict resource -> App_error.Conflict resource
  | Use_case_error.Dependency_failure error -> error

let respond_application_error request error =
  respond_error request (application_error error)


let respond_request_error _request = function
  | Request_error.Malformed_body message ->
      Http.json ~status:unprocessable_entity (error_json "body" message)
  | Request_error.Payload_too_large ->
      Http.json ~status:`Payload_Too_Large (error_json "body" "is too large")
  | Request_error.Unsupported_media_type ->
      Http.json ~status:`Unsupported_Media_Type
        (error_json "contentType" "must be application/json")

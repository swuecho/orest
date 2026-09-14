let error_json = Realworld_error_dto.one

let error_body = function
  | App_error.Invalid_input errors -> Realworld_error_dto.validation errors
  | App_error.Missing_token -> error_json "token" "is missing"
  | App_error.Unauthorized -> error_json "token" "is invalid or missing"
  | App_error.Invalid_credentials -> error_json "credentials" "invalid"
  | App_error.Forbidden resource -> error_json resource "forbidden"
  | App_error.Conflict resource -> error_json resource "has already been taken"
  | App_error.Not_found resource -> error_json resource "not found"
  | App_error.Method_not_allowed methods ->
      error_json "method" ("must be one of " ^ String.concat ", " methods)
  | App_error.Infrastructure_failure _ -> error_json "server" "internal server error"
  | App_error.Application_error { name; message } -> error_json name message

let request_error_body = function
  | Request_error.Malformed_body message -> error_json "body" message
  | Request_error.Payload_too_large -> error_json "body" "is too large"
  | Request_error.Unsupported_media_type ->
      error_json "contentType" "must be application/json"

(* The RealWorld specification answers unparseable JSON with 422 rather than 400. Every
   other status comes from the shared framework policy. *)
let request_error_status = function
  | Request_error.Malformed_body _ -> Error_policy.unprocessable_entity
  | error -> Error_policy.status_of_request_error error

let respond_error request error =
  Error_policy.error_responder ~body:error_body request error

let respond_request_error request error =
  Error_policy.request_error_responder ~status:request_error_status
    ~body:request_error_body request error

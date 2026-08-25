type validation_error = Validation.error = { field : string; message : string }

type t =
  | Invalid_request of string
  | Invalid_input of validation_error list
  | Payload_too_large
  | Unsupported_media_type
  | Missing_token
  | Unauthorized
  | Invalid_credentials
  | Forbidden of string
  | Conflict of string
  | Not_found of string
  | Repository_failure of string

let invalid_input errors = Invalid_input errors
let invalid field message = Invalid_input [ { field; message } ]
let repository_failure details = Repository_failure details

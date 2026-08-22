type t =
  | Invalid_request of string
  | Validation of string * string
  | Validation_errors of Validation.errors
  | Missing_token
  | Unauthorized
  | Invalid_credentials
  | Forbidden of string
  | Conflict of string
  | Not_found of string
  | Repository_failure of string

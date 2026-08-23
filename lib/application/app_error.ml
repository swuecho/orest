type t =
  | Invalid_request of string
  | Invalid_input of Validation.errors
  | Missing_token
  | Unauthorized
  | Invalid_credentials
  | Forbidden of string
  | Conflict of string
  | Not_found of string
  | Repository_failure of string

let invalid_input errors = Invalid_input errors

let invalid field message =
  Invalid_input [ { Validation.field; message } ]

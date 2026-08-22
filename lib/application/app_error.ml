type t =
  | Invalid_request of string
  | Validation of string * string
  | Unauthorized
  | Forbidden of string
  | Conflict of string
  | Not_found of string
  | Repository_failure of string

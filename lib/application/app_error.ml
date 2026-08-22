type t =
  | Invalid_request of string
  | Not_found of string
  | Repository_failure of string

type validation_error = Validation.error = { field : string; message : string }

type infrastructure_failure_kind =
  | Unavailable
  | Timeout
  | Constraint_violation of string option
  | Unexpected

type infrastructure_failure = {
  component : string;
  operation : string;
  kind : infrastructure_failure_kind;
  diagnostic : string;
}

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
  | Infrastructure_failure of infrastructure_failure

let invalid_input errors = Invalid_input errors
let invalid field message = Invalid_input [ { field; message } ]

let infrastructure_failure ~component ~operation ~kind ~diagnostic =
  Infrastructure_failure { component; operation; kind; diagnostic }

let infrastructure_kind_name = function
  | Unavailable -> "unavailable"
  | Timeout -> "timeout"
  | Constraint_violation _ -> "constraint_violation"
  | Unexpected -> "unexpected"

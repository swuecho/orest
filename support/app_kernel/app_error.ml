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

type application_error = { name : string; message : string }

type t =
  | Invalid_input of validation_error list
  | Missing_token
  | Unauthorized
  | Invalid_credentials
  | Forbidden of string
  | Conflict of string
  | Not_found of string
  | Method_not_allowed of string list
  | Too_many_requests
  | Infrastructure_failure of infrastructure_failure
  | Application_error of application_error

let invalid_input errors = Invalid_input errors
let invalid field message = Invalid_input [ { field; message } ]
let application ~name ~message = Application_error { name; message }

let infrastructure_failure ~component ~operation ~kind ~diagnostic =
  Infrastructure_failure { component; operation; kind; diagnostic }

let infrastructure_kind_name = function
  | Unavailable -> "unavailable"
  | Timeout -> "timeout"
  | Constraint_violation _ -> "constraint_violation"
  | Unexpected -> "unexpected"

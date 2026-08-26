type validation_error = Validation.error = { field : string; message : string }

type infrastructure_failure_kind =
  | Unavailable
  | Timeout
  | Constraint_violation of string option
  | Unexpected

type infrastructure_failure = private {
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

val invalid_input : validation_error list -> t
val invalid : string -> string -> t

val infrastructure_failure :
  component:string ->
  operation:string ->
  kind:infrastructure_failure_kind ->
  diagnostic:string ->
  t

val infrastructure_kind_name : infrastructure_failure_kind -> string

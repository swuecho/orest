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
  | Invalid_input of validation_error list
  | Missing_token
  | Unauthorized
  | Invalid_credentials
  | Forbidden of string
  | Conflict of string
  | Not_found of string
  | Method_not_allowed of string list
      (** A known path was requested with a method it does not support; the list is the
          methods that are available. Produced by the server's router fallback, not by
          endpoint handlers. *)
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

(** The account wire contract: registration, login, and the current user.

    One spec per operation, implemented by [Account_controller] and read by the contract
    tools. The paths and operation ids are historical, so existing clients keep working.
*)

val login_user :
  unit ->
  ( 'r,
    'r,
    Account_dto.login_request,
    Account_dto.login_request,
    Account.t * string,
    Account_dto.user )
  Spec.t
(** Log in. *)

val register_user :
  unit ->
  ( 'r,
    'r,
    Account_dto.registration_request,
    Account_dto.registration_request,
    Account.t * string,
    Account_dto.user )
  Spec.t
(** Register a user. *)

val get_current_user :
  unit -> ('r, 'r, Account.t * string, Account_dto.user) Spec.no_body
(** Get the current user. *)

val update_current_user :
  unit ->
  ( 'r,
    'r,
    Account_dto.update_request,
    Account_dto.update_request,
    Account.t * string,
    Account_dto.user )
  Spec.t
(** Update the current user. *)

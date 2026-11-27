(** Account HTTP delivery: registration, login, and self-update. *)

type authentication = Account.t Authentication.scheme

val validate_login : Account_dto.login_request -> Account_input.credentials Validation.t

val validate_registration :
  Account_dto.registration_request -> Account_input.registration Validation.t

val validate_update : Account_dto.update_request -> Account_input.update Validation.t
val endpoints : unit -> (authentication, Account_service.t) Endpoint.deferred list

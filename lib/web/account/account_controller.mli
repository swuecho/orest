(** Account HTTP delivery: registration, login, and self-update. *)

type authentication = Account.t Authentication.scheme

val endpoints : unit -> (authentication, Account_service.t) Endpoint.deferred list

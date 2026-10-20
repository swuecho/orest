(** Account HTTP delivery: registration, login, and self-update. *)

type authentication = Account.t Authentication.scheme

val endpoints : auth:authentication -> Account_service.t -> Endpoint.t list

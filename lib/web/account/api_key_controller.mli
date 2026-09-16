(** HTTP delivery for machine credentials. A key is owned by the authenticated user and
    minted, listed, and revoked through the account area. *)

type authentication = Account.t Authentication.scheme

val endpoints : auth:authentication -> Api_key_service.t -> Endpoint.t list
(** Every API-key endpoint. *)

val routes : auth:authentication -> service:Api_key_service.t -> Dream.route list
(** {!endpoints} assembled into Dream routes. *)

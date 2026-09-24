(** HTTP delivery for machine credentials. A key is owned by the authenticated user and
    minted, listed, and revoked through the account area. *)

type authentication = User_id.t Authentication.policy
(** A policy that requires a token and delivers the acting user's id. *)

val endpoints : auth:authentication -> Api_key_service.t -> Endpoint.t list
(** Every API-key endpoint. *)

val routes : auth:authentication -> service:Api_key_service.t -> Dream.route list
(** {!endpoints} assembled into Dream routes. *)

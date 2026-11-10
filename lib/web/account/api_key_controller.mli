(** HTTP delivery for machine credentials. A key is owned by the authenticated user and
    minted, listed, and revoked through the account area. *)

type authentication = User_id.t Authentication.policy
(** A policy that requires a token and delivers the acting user's id. *)

val endpoints : unit -> (authentication, Api_key_service.t) Endpoint.deferred list
(** Every API-key endpoint. *)

(** HTTP delivery for the registry feature.

    Controllers parse inputs, scope them to the acting user's project, and invoke the
    entry service; they contain no persistence, authorization, or versioning rules.
    This signature is the module's reading interface: an endpoint list and the Dream
    routes built from it, both parameterized by the authentication policy and service.
*)

type authentication = User_id.t Authentication.policy
(** A policy that requires a token and delivers the acting user's id. *)

val endpoints : auth:authentication -> Entry_service.t -> Endpoint.t list
(** Every registry endpoint. Pass the result to {!Orest_web_runtime.Server.handler} with the
    other features' endpoints, or use {!routes} for a Dream router. *)

val routes :
  auth:authentication -> service:Entry_service.t -> Dream.route list
(** {!endpoints} assembled into Dream routes, with duplicate routes and operation ids
    rejected. *)

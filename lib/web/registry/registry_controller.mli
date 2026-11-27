(** HTTP delivery for the registry feature.

    Controllers parse inputs, scope them to the acting user's project, and invoke the
    entry service; they contain no persistence, authorization, or versioning rules. This
    signature is the module's reading interface: an endpoint list parameterized by the
    authentication policy and service. *)

type authentication = User_id.t Authentication.policy
(** A policy that requires a token and delivers the acting user's id. *)

val validate_create :
  Registry_dto.create_request -> Entry_service.create_input Validation.t

val validate_save : Registry_dto.save_request -> Entry_service.save_input Validation.t

val validate_update :
  Registry_dto.update_request -> Entry_service.metadata_input Validation.t

val endpoints : unit -> (authentication, Entry_service.t) Endpoint.deferred list
(** Every registry endpoint. Pass the result to {!Orest_web_runtime.Server.handler} with
    the other features' endpoints. *)

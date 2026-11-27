(** HTTP delivery for the workspace feature: teams, projects, membership, and the tag
    catalogue. Controllers validate inputs and invoke the workspace service; they
    contain no persistence or policy. *)

type authentication = User_id.t Authentication.policy
(** A policy that requires a token and delivers the acting user's id. *)

type services = {
  service : Workspace_service.t;
  find_user : User_id.t -> Account.t option App_effect.t;
}
(** What the handlers call. [find_user] resolves the authenticated user's profile for
    [GET /api/me], which the account port owns. *)

val validate_tag : Workspace_dto.tag_request -> Workspace_service.tag_input Validation.t

val endpoints : unit -> (authentication, services) Endpoint.deferred list
(** Every workspace endpoint, awaiting its policy and {!services}. *)

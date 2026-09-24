(** HTTP delivery for the workspace feature: teams, projects, membership, and the tag
    catalogue. Controllers validate inputs and invoke the workspace service; they
    contain no persistence or policy. *)

type authentication = User_id.t Authentication.policy
(** A policy that requires a token and delivers the acting user's id. *)

val endpoints :
  auth:authentication ->
  find_user:(User_id.t -> Account.t option App_effect.t) ->
  Workspace_service.t ->
  Endpoint.t list
(** Every workspace endpoint. [find_user] resolves the authenticated user's profile for
    [GET /api/me], which the account port owns. *)

val routes :
  auth:authentication ->
  find_user:(User_id.t -> Account.t option App_effect.t) ->
  service:Workspace_service.t ->
  Dream.route list
(** {!endpoints} assembled into Dream routes. *)

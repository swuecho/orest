(** The workspace wire contract: teams, projects, membership, and the tag catalogue.

    One spec per operation, implemented by [Workspace_controller] and read by the
    contract tools. *)

val get_me : unit -> ('r, 'r, Workspace_dto.me, Workspace_dto.me) Spec.no_body
(** Current user. *)

val list_teams : unit -> ('r, 'r, Team.t list, Team.t list) Spec.no_body

val create_team :
  unit ->
  ( 'r,
    'r,
    Workspace_dto.create_team_input_wire,
    Workspace_dto.create_team_input,
    Team.t,
    Team.t )
  Spec.t
(** Create a team. *)

val get_team : unit -> (Team_id.t -> 'r, 'r, Team.t, Team.t) Spec.no_body
(** Get a team. *)

val update_team :
  unit ->
  ( Team_id.t -> 'r,
    'r,
    Workspace_dto.update_team_input_wire,
    Workspace_dto.update_team_input,
    Team.t,
    Team.t )
  Spec.t
(** Update a team. *)

val delete_team : unit -> (Team_id.t -> 'r, 'r, unit, unit) Spec.no_body
(** Delete a team. *)

val list_team_members :
  unit ->
  (Team_id.t -> 'r, 'r, Team_member.t list, Workspace_dto.team_member list) Spec.no_body

val list_team_users :
  unit -> (Team_id.t -> 'r, 'r, User_summary.t list, User_summary.t list) Spec.no_body

val upsert_team_member :
  unit ->
  ( Team_id.t -> User_id.t -> 'r,
    'r,
    Workspace_dto.member_input_wire,
    Workspace_dto.member_input,
    Team_member.t list,
    Workspace_dto.team_member list )
  Spec.t
(** Add or update a team member. *)

val remove_team_member :
  unit -> (Team_id.t -> User_id.t -> 'r, 'r, unit, unit) Spec.no_body
(** Remove a team member. *)

val list_team_projects :
  unit -> (Team_id.t -> 'r, 'r, Project.t list, Project.t list) Spec.no_body

val create_project :
  unit ->
  ( Team_id.t -> 'r,
    'r,
    Workspace_dto.create_project_input_wire,
    Workspace_dto.create_project_input,
    Project.t,
    Project.t )
  Spec.t
(** Create a project. *)

val list_projects : unit -> ('r, 'r, Project.t list, Project.t list) Spec.no_body

val get_project : unit -> (Project_id.t -> 'r, 'r, Project.t, Project.t) Spec.no_body
(** Get a project. *)

val update_project :
  unit ->
  ( Project_id.t -> 'r,
    'r,
    Workspace_dto.update_project_input_wire,
    Workspace_dto.update_project_input,
    Project.t,
    Project.t )
  Spec.t
(** Update a project. *)

val delete_project : unit -> (Project_id.t -> 'r, 'r, unit, unit) Spec.no_body
(** Delete a project. *)

val list_project_members :
  unit ->
  ( Project_id.t -> 'r,
    'r,
    Project_member.t list,
    Workspace_dto.project_member list )
  Spec.no_body

val list_project_users :
  unit ->
  (Project_id.t -> 'r, 'r, User_summary.t list, User_summary.t list) Spec.no_body

val upsert_project_member :
  unit ->
  ( Project_id.t -> User_id.t -> 'r,
    'r,
    Workspace_dto.member_input_wire,
    Workspace_dto.member_input,
    Project_member.t list,
    Workspace_dto.project_member list )
  Spec.t
(** Add or update a project member. *)

val remove_project_member :
  unit -> (Project_id.t -> User_id.t -> 'r, 'r, unit, unit) Spec.no_body
(** Remove a project member. *)

val list_project_tags :
  unit ->
  ( Project_id.t -> 'r,
    'r,
    Project_tag.t list,
    Workspace_dto.project_tag list )
  Spec.no_body

val upsert_project_tag :
  unit ->
  ( Project_id.t -> Tag_name.t -> 'r,
    'r,
    Workspace_dto.tag_request,
    Workspace_service.tag_input,
    Project_tag.t,
    Workspace_dto.project_tag )
  Spec.t
(** Add or update a project tag. *)

val delete_project_tag :
  unit -> (Project_id.t -> Tag_name.t -> 'r, 'r, unit, unit) Spec.no_body
(** Delete a project tag. *)

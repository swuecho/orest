(** The workspace wire contract: teams, projects, membership, and the tag catalogue.

    One spec per operation, implemented by [Workspace_controller] and read by the
    contract tools. *)

val get_me : unit -> ('r, 'r, 'ret, Workspace_dto.me) Spec.wire_no_body
(** Current user. *)

val list_teams : unit -> ('r, 'r, 'ret, Team.t list) Spec.wire_no_body

val create_team :
  unit ->
  ( 'r,
    'r,
    'ret,
    Workspace_dto.create_team_input_wire,
    Workspace_dto.create_team_input,
    Team.t )
  Spec.wire_response
(** Create a team. *)

val get_team : unit -> (Team_id.t -> 'r, 'r, 'ret, Team.t) Spec.wire_no_body
(** Get a team. *)

val update_team :
  unit ->
  ( Team_id.t -> 'r,
    'r,
    'ret,
    Workspace_dto.update_team_input_wire,
    Workspace_dto.update_team_input,
    Team.t )
  Spec.wire_response
(** Update a team. *)

val delete_team : unit -> (Team_id.t -> 'r, 'r, 'ret, unit) Spec.wire_no_body
(** Delete a team. *)

val list_team_members :
  unit ->
  ( Team_id.t -> 'r,
    'r,
    'ret,
    Team_member.t list,
    Workspace_dto.team_member list )
  Spec.no_body

val list_team_users :
  unit -> (Team_id.t -> 'r, 'r, 'ret, User_summary.t list) Spec.wire_no_body

val upsert_team_member :
  unit ->
  ( Team_id.t -> User_id.t -> 'r,
    'r,
    'ret,
    Workspace_dto.member_input_wire,
    Workspace_dto.member_input,
    Team_member.t list,
    Workspace_dto.team_member list )
  Spec.with_body
(** Add or update a team member. *)

val remove_team_member :
  unit -> (Team_id.t -> User_id.t -> 'r, 'r, 'ret, unit) Spec.wire_no_body
(** Remove a team member. *)

val list_team_projects :
  unit -> (Team_id.t -> 'r, 'r, 'ret, Project.t list) Spec.wire_no_body

val create_project :
  unit ->
  ( Team_id.t -> 'r,
    'r,
    'ret,
    Workspace_dto.create_project_input_wire,
    Workspace_dto.create_project_input,
    Project.t )
  Spec.wire_response
(** Create a project. *)

val list_projects : unit -> ('r, 'r, 'ret, Project.t list) Spec.wire_no_body

val get_project : unit -> (Project_id.t -> 'r, 'r, 'ret, Project.t) Spec.wire_no_body
(** Get a project. *)

val update_project :
  unit ->
  ( Project_id.t -> 'r,
    'r,
    'ret,
    Workspace_dto.update_project_input_wire,
    Workspace_dto.update_project_input,
    Project.t )
  Spec.wire_response
(** Update a project. *)

val delete_project : unit -> (Project_id.t -> 'r, 'r, 'ret, unit) Spec.wire_no_body
(** Delete a project. *)

val list_project_members :
  unit ->
  ( Project_id.t -> 'r,
    'r,
    'ret,
    Project_member.t list,
    Workspace_dto.project_member list )
  Spec.no_body

val list_project_users :
  unit -> (Project_id.t -> 'r, 'r, 'ret, User_summary.t list) Spec.wire_no_body

val upsert_project_member :
  unit ->
  ( Project_id.t -> User_id.t -> 'r,
    'r,
    'ret,
    Workspace_dto.member_input_wire,
    Workspace_dto.member_input,
    Project_member.t list,
    Workspace_dto.project_member list )
  Spec.with_body
(** Add or update a project member. *)

val remove_project_member :
  unit -> (Project_id.t -> User_id.t -> 'r, 'r, 'ret, unit) Spec.wire_no_body
(** Remove a project member. *)

val list_project_tags :
  unit ->
  ( Project_id.t -> 'r,
    'r,
    'ret,
    Project_tag.t list,
    Workspace_dto.project_tag list )
  Spec.no_body

val upsert_project_tag :
  unit ->
  ( Project_id.t -> Tag_name.t -> 'r,
    'r,
    'ret,
    Workspace_dto.tag_request,
    Workspace_dto.tag_request,
    Project_tag.t,
    Workspace_dto.project_tag )
  Spec.with_body
(** Add or update a project tag. *)

val delete_project_tag :
  unit -> (Project_id.t -> Tag_name.t -> 'r, 'r, 'ret, unit) Spec.wire_no_body
(** Delete a project tag. *)

(** Outbound capability for teams and projects: membership, roles, project settings, and
    the tag catalogue. *)

type new_team = { slug : Team_slug.t; name : string; created_by : User_id.t }

type new_project = {
  team_id : Team_id.t;
  slug : Project_slug.t;
  name : string;
  description : string option;
  created_by : User_id.t;
}

type project_update = { name : string; description : string option }

type tag_update = {
  display_name : string option;
  color : string option;
  protected : bool;
  position : int;
}

type t = {
  ensure_default_project : User_id.t -> Project_id.t App_effect.t;
      (** The project a user falls back to when a request does not name one. Idempotent.
      *)
  project_role : User_id.t -> Project_id.t -> Team_role.t option App_effect.t;
      (** Effective role: the greater of the team role and any project override. *)
  project_tag_protected : Project_id.t -> Tag_name.t -> bool App_effect.t;
  create_team : new_team -> Team.t App_effect.t;
      (** Inserts one team, failing with {!App_error.Conflict} on a duplicate slug. It
          does not add the creator to the team: call {!upsert_team_member} with the
          returned team inside one {!Transaction_port.run} so both writes commit or both
          roll back. *)
  find_team : Team_id.t -> Team.t option App_effect.t;
  find_team_by_slug : Team_slug.t -> Team.t option App_effect.t;
  list_teams_for_user : User_id.t -> Team.t list App_effect.t;
  update_team : Team_id.t -> string -> Team.t option App_effect.t;
  delete_team : Team_id.t -> unit App_effect.t;
  team_role : User_id.t -> Team_id.t -> Team_role.t option App_effect.t;
  list_team_members : Team_id.t -> Team_member.t list App_effect.t;
  list_team_users : Team_id.t -> User_summary.t list App_effect.t;
  upsert_team_member : Team_id.t -> User_id.t -> Team_role.t -> unit App_effect.t;
  remove_team_member : Team_id.t -> User_id.t -> unit App_effect.t;
  create_project : new_project -> Project.t App_effect.t;
      (** Inserts one project, failing with {!App_error.Conflict} on a duplicate slug. It
          does not add the creator as a member: call {!upsert_project_member} with the
          returned project inside one {!Transaction_port.run}. *)
  find_project : Project_id.t -> Project.t option App_effect.t;
  find_project_by_slug : Project_slug.t -> Project.t option App_effect.t;
  list_projects_for_user : User_id.t -> Project.t list App_effect.t;
  update_project : Project_id.t -> project_update -> Project.t option App_effect.t;
  delete_project : Project_id.t -> unit App_effect.t;
  list_project_members : Project_id.t -> Project_member.t list App_effect.t;
  list_project_users : Project_id.t -> User_summary.t list App_effect.t;
  upsert_project_member : Project_id.t -> User_id.t -> Team_role.t -> unit App_effect.t;
  remove_project_member : Project_id.t -> User_id.t -> unit App_effect.t;
  list_project_tags : Project_id.t -> Project_tag.t list App_effect.t;
  upsert_project_tag :
    Project_id.t -> Tag_name.t -> tag_update -> User_id.t -> unit App_effect.t;
  delete_project_tag : Project_id.t -> Tag_name.t -> unit App_effect.t;
}

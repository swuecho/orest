(** Workspace use cases: teams, projects, membership, roles, and the tag catalogue.
    Every use case takes the acting user and enforces the role thresholds. Construct
    from the workspace port and the transaction port. *)

type tag_input = {
  display_name : string option;
  color : string option;
  protected : bool;
  position : int;
}

type team_view = { team : Team.t; role : Team_role.t }
type project_view = { project : Project.t; role : Team_role.t option }
type me = { teams : team_view list; projects : project_view list }

type t = {
  me : actor:User_id.t -> me App_effect.t;
  create_team : actor:User_id.t -> Team_slug.t -> string -> Team.t App_effect.t;
  list_teams : actor:User_id.t -> Team.t list App_effect.t;
  get_team : actor:User_id.t -> Team_id.t -> Team.t App_effect.t;
  update_team : actor:User_id.t -> Team_id.t -> string -> Team.t App_effect.t;
  delete_team : actor:User_id.t -> Team_id.t -> unit App_effect.t;
  list_team_members : actor:User_id.t -> Team_id.t -> Team_member.t list App_effect.t;
  list_team_users : actor:User_id.t -> Team_id.t -> User_summary.t list App_effect.t;
  upsert_team_member :
    actor:User_id.t -> Team_id.t -> User_id.t -> Team_role.t -> unit App_effect.t;
  remove_team_member : actor:User_id.t -> Team_id.t -> User_id.t -> unit App_effect.t;
  create_project :
    actor:User_id.t ->
    Team_id.t ->
    Project_slug.t ->
    string ->
    string option ->
    Project.t App_effect.t;
  list_projects : actor:User_id.t -> Project.t list App_effect.t;
  list_team_projects : actor:User_id.t -> Team_id.t -> Project.t list App_effect.t;
  get_project : actor:User_id.t -> Project_id.t -> Project.t App_effect.t;
  update_project :
    actor:User_id.t -> Project_id.t -> string -> string option -> Project.t App_effect.t;
  delete_project : actor:User_id.t -> Project_id.t -> unit App_effect.t;
  list_project_members :
    actor:User_id.t -> Project_id.t -> Project_member.t list App_effect.t;
  list_project_users :
    actor:User_id.t -> Project_id.t -> User_summary.t list App_effect.t;
  upsert_project_member :
    actor:User_id.t -> Project_id.t -> User_id.t -> Team_role.t -> unit App_effect.t;
  remove_project_member :
    actor:User_id.t -> Project_id.t -> User_id.t -> unit App_effect.t;
  list_project_tags :
    actor:User_id.t -> Project_id.t -> Project_tag.t list App_effect.t;
  upsert_project_tag :
    actor:User_id.t ->
    Project_id.t ->
    Tag_name.t ->
    tag_input ->
    Project_tag.t App_effect.t;
  delete_project_tag :
    actor:User_id.t -> Project_id.t -> Tag_name.t -> unit App_effect.t;
}

val create : transaction:Transaction_port.t -> repositories:Repository_set.t -> t

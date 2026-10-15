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

type t = { transaction : Transaction_port.t; repositories : Repository_set.t }
(** What the service reads and writes through. *)

val me : t -> actor:User_id.t -> me App_effect.t
val create_team : t -> actor:User_id.t -> Team_slug.t -> string -> Team.t App_effect.t
val list_teams : t -> actor:User_id.t -> Team.t list App_effect.t
val get_team : t -> actor:User_id.t -> Team_id.t -> Team.t App_effect.t
val update_team : t -> actor:User_id.t -> Team_id.t -> string -> Team.t App_effect.t
val delete_team : t -> actor:User_id.t -> Team_id.t -> unit App_effect.t

val list_team_members :
  t -> actor:User_id.t -> Team_id.t -> Team_member.t list App_effect.t

val list_team_users :
  t -> actor:User_id.t -> Team_id.t -> User_summary.t list App_effect.t

val upsert_team_member :
  t -> actor:User_id.t -> Team_id.t -> User_id.t -> Team_role.t -> unit App_effect.t

val remove_team_member :
  t -> actor:User_id.t -> Team_id.t -> User_id.t -> unit App_effect.t

val create_project :
  t ->
  actor:User_id.t ->
  Team_id.t ->
  Project_slug.t ->
  string ->
  string option ->
  Project.t App_effect.t

val list_projects : t -> actor:User_id.t -> Project.t list App_effect.t

val list_team_projects :
  t -> actor:User_id.t -> Team_id.t -> Project.t list App_effect.t

val get_project : t -> actor:User_id.t -> Project_id.t -> Project.t App_effect.t

val update_project :
  t ->
  actor:User_id.t ->
  Project_id.t ->
  string ->
  string option ->
  Project.t App_effect.t

val delete_project : t -> actor:User_id.t -> Project_id.t -> unit App_effect.t

val list_project_members :
  t -> actor:User_id.t -> Project_id.t -> Project_member.t list App_effect.t

val list_project_users :
  t -> actor:User_id.t -> Project_id.t -> User_summary.t list App_effect.t

val upsert_project_member :
  t -> actor:User_id.t -> Project_id.t -> User_id.t -> Team_role.t -> unit App_effect.t

val remove_project_member :
  t -> actor:User_id.t -> Project_id.t -> User_id.t -> unit App_effect.t

val list_project_tags :
  t -> actor:User_id.t -> Project_id.t -> Project_tag.t list App_effect.t

val upsert_project_tag :
  t ->
  actor:User_id.t ->
  Project_id.t ->
  Tag_name.t ->
  tag_input ->
  Project_tag.t App_effect.t

val delete_project_tag :
  t -> actor:User_id.t -> Project_id.t -> Tag_name.t -> unit App_effect.t

(** Registry use cases: create entries, append versions when content changes, and point
    free-form tags at versions. Every use case takes the acting user and the project it
    applies to, and enforces the role/capability matrix. Construct from the workspace
    and entry ports so callers cannot bypass authorization or the append-only save rule.
*)

type create_input = {
  kind : Entry_kind.t;
  name : Entry_name.t;
  description : string option;
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
}

type save_input = {
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
  base_version : int option;
}

type metadata_input = {
  description : string option;
  visibility : Entry_visibility.t option;
  status : Entry_status.t option;
}

type view = {
  entry : Entry.t;
  latest : Entry_version.t option;
  tags : Tag_assignment.t list;
  owners : User_id.t list;
  watchers : User_id.t list;
  starred : bool;
  comment_count : int;
}
(** An entry with its newest version and current tag assignments. *)

type save_result = { version : Entry_version.t; created : bool }
(** [created] is false when the save was a no-op because the content matched the newest
    version. *)

type t = { workspace : Workspace_port.t; repository : Entry_port.t }
(** What the service reads and writes through. *)

val create :
  t -> actor:User_id.t -> project_id:Project_id.t -> create_input -> view App_effect.t

val get :
  t -> actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> view App_effect.t

val list : t -> actor:User_id.t -> Entry_filter.t -> Entry.t list App_effect.t

val update_metadata :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  metadata_input ->
  Entry.t App_effect.t

val delete :
  t -> actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t

val list_versions :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  Entry_version.t list App_effect.t

val get_version :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  int ->
  Entry_version.t App_effect.t

val save :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  save_input ->
  save_result App_effect.t

val resolve :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  Tag_name.t option ->
  Entry_version.t App_effect.t

val list_assignments :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  Tag_assignment.t list App_effect.t

val assign :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  Tag_name.t ->
  int ->
  unit App_effect.t

val unassign :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  Tag_name.t ->
  unit App_effect.t

val list_activity :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t option ->
  Pagination.t ->
  Activity.t list App_effect.t

val list_comments :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  Entry_comment.t list App_effect.t

val create_comment :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  body:string ->
  version_number:int option ->
  parent_id:int64 option ->
  Entry_comment.t App_effect.t

val update_comment :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  comment_id:int64 ->
  body:string ->
  Entry_comment.t App_effect.t

val delete_comment :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  comment_id:int64 ->
  unit App_effect.t

val set_comment_resolved :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  comment_id:int64 ->
  resolved:bool ->
  Entry_comment.t App_effect.t

val add_owner :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  User_id.t ->
  unit App_effect.t

val remove_owner :
  t ->
  actor:User_id.t ->
  project_id:Project_id.t ->
  Entry_id.t ->
  User_id.t ->
  unit App_effect.t

val watch :
  t -> actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t

val unwatch :
  t -> actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t

val star :
  t -> actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t

val unstar :
  t -> actor:User_id.t -> project_id:Project_id.t -> Entry_id.t -> unit App_effect.t

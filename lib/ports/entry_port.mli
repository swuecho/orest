(** Outbound capability for the registry aggregate: entries, their immutable versions,
    and the free-form tags that point at versions. Entries are scoped to a project. *)

type new_entry = {
  project_id : Project_id.t;
  kind : Entry_kind.t;
  name : Entry_name.t;
  description : string option;
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
  author_id : User_id.t;
}

type metadata_update = {
  description : string option;
  visibility : Entry_visibility.t;
  status : Entry_status.t;
}

type save = {
  entry_id : Entry_id.t;
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
  author_id : User_id.t;
  base_version : int option;
}

(** The result of an append-only save. [Stale] carries the current newest version number
    so the caller can report a conflict; [Entry_missing] means the entry does not exist.
*)
type save_outcome =
  | Saved of { version : Entry_version.t; created : bool }
  | Stale of int
  | Entry_missing

type new_comment = {
  project_id : Project_id.t;
  entry_id : Entry_id.t;
  version_number : int option;
  parent_id : int64 option;
  author_id : User_id.t;
  body : string;
}

type t = {
  create : new_entry -> (Entry.t * Entry_version.t) App_effect.t;
  find : Entry_id.t -> Entry.t option App_effect.t;
  list : Entry_filter.t -> Entry.t list App_effect.t;
  update_metadata :
    Entry_id.t -> User_id.t -> metadata_update -> Entry.t option App_effect.t;
  delete : Entry_id.t -> unit App_effect.t;
  list_versions : Entry_id.t -> Entry_version.t list App_effect.t;
  find_version : Entry_id.t -> int -> Entry_version.t option App_effect.t;
  save : save -> save_outcome App_effect.t;
  resolve : Entry_id.t -> Tag_name.t option -> Entry_version.t option App_effect.t;
  list_assignments : Entry_id.t -> Tag_assignment.t list App_effect.t;
  assign : Entry_id.t -> Tag_name.t -> int64 -> User_id.t -> unit App_effect.t;
  unassign : Entry_id.t -> Tag_name.t -> User_id.t -> unit App_effect.t;
  list_tags : Project_id.t -> Tag_name.t list App_effect.t;
  delete_tag : Project_id.t -> Tag_name.t -> unit App_effect.t;
  list_activity :
    Project_id.t -> Entry_id.t option -> Pagination.t -> Activity.t list App_effect.t;
  list_owners : Entry_id.t -> User_id.t list App_effect.t;
  add_owner : Entry_id.t -> User_id.t -> User_id.t -> unit App_effect.t;
  remove_owner : Entry_id.t -> User_id.t -> User_id.t -> unit App_effect.t;
  list_watchers : Entry_id.t -> User_id.t list App_effect.t;
  watch : Entry_id.t -> User_id.t -> unit App_effect.t;
  unwatch : Entry_id.t -> User_id.t -> unit App_effect.t;
  star : Entry_id.t -> User_id.t -> unit App_effect.t;
  unstar : Entry_id.t -> User_id.t -> unit App_effect.t;
  is_starred : Entry_id.t -> User_id.t -> bool App_effect.t;
  count_comments : Entry_id.t -> int App_effect.t;
  list_comments : Entry_id.t -> Entry_comment.t list App_effect.t;
  create_comment : new_comment -> Entry_comment.t App_effect.t;
  find_comment : int64 -> Entry_comment.t option App_effect.t;
  update_comment : Entry_id.t -> int64 -> string -> Entry_comment.t option App_effect.t;
  delete_comment : Entry_id.t -> int64 -> unit App_effect.t;
  resolve_comment :
    Entry_id.t -> int64 -> User_id.t -> Entry_comment.t option App_effect.t;
  unresolve_comment : Entry_id.t -> int64 -> Entry_comment.t option App_effect.t;
}

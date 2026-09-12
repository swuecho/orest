(** Outbound capability for the registry aggregate: entries, their immutable versions,
    and the free-form tags that point at versions. *)

type new_entry = {
  kind : Entry_kind.t;
  name : Entry_name.t;
  description : string option;
  content : Entry_content.t;
  format : Entry_format.t;
  message : string option;
  author_id : User_id.t;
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

type t = {
  create : new_entry -> (Entry.t * Entry_version.t) App_effect.t;
  find : Entry_id.t -> Entry.t option App_effect.t;
  list : Entry_filter.t -> Entry.t list App_effect.t;
  update_description : Entry_id.t -> string option -> Entry.t option App_effect.t;
  delete : Entry_id.t -> unit App_effect.t;
  list_versions : Entry_id.t -> Entry_version.t list App_effect.t;
  find_version : Entry_id.t -> int -> Entry_version.t option App_effect.t;
  save : save -> save_outcome App_effect.t;
  resolve : Entry_id.t -> Tag_name.t option -> Entry_version.t option App_effect.t;
  list_assignments : Entry_id.t -> Tag_assignment.t list App_effect.t;
  assign : Entry_id.t -> Tag_name.t -> int64 -> User_id.t -> unit App_effect.t;
  unassign : Entry_id.t -> Tag_name.t -> unit App_effect.t;
  list_tags : unit -> Tag_name.t list App_effect.t;
  delete_tag : Tag_name.t -> unit App_effect.t;
}

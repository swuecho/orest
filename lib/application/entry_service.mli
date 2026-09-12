(** Registry use cases: create entries, append versions when content changes, and point
    free-form tags at versions. Construct from an outbound port so callers cannot bypass
    the append-only save rule. *)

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

type view = {
  entry : Entry.t;
  latest : Entry_version.t option;
  tags : Tag_assignment.t list;
}
(** An entry with its newest version and current tag assignments. *)

type save_result = { version : Entry_version.t; created : bool }
(** [created] is false when the save was a no-op because the content matched the newest
    version. *)

type t = private {
  create : author_id:User_id.t -> create_input -> view App_effect.t;
  get : Entry_id.t -> view App_effect.t;
  list : Entry_filter.t -> Entry.t list App_effect.t;
  update_description : Entry_id.t -> string option -> Entry.t App_effect.t;
  delete : Entry_id.t -> unit App_effect.t;
  list_versions : Entry_id.t -> Entry_version.t list App_effect.t;
  get_version : Entry_id.t -> int -> Entry_version.t App_effect.t;
  save : user_id:User_id.t -> Entry_id.t -> save_input -> save_result App_effect.t;
  resolve : Entry_id.t -> Tag_name.t option -> Entry_version.t App_effect.t;
  list_assignments : Entry_id.t -> Tag_assignment.t list App_effect.t;
  assign : user_id:User_id.t -> Entry_id.t -> Tag_name.t -> int -> unit App_effect.t;
  unassign : Entry_id.t -> Tag_name.t -> unit App_effect.t;
  list_tags : unit -> Tag_name.t list App_effect.t;
  delete_tag : Tag_name.t -> unit App_effect.t;
}

val create : Entry_port.t -> t

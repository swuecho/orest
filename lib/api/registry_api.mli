(** The registry wire contract: entries, versions, tags, activity, comments, owners,
    watches, and stars, all scoped to a project.

    One spec per operation, implemented by [Registry_controller] and read by the
    contract tools. A spec is a [unit ->] function so that a server and a client can
    each instantiate its route's result type. *)

type list_params = {
  kind : Entry_kind.t option;
  tag : Tag_name.t option;
  status : Entry_status.t option;
  starred : bool option;
  query : string option;
  pagination : Pagination.t;
}
(** The [listProjectRegistryEntries] query, as its handler receives it. *)

val list_project_registry_entries :
  unit -> (Project_id.t -> list_params -> 'r, 'r, 'ret, Entry.t list) Spec.wire_no_body
(** List entries. *)

val create_project_registry_entry :
  unit ->
  ( Project_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.create_request,
    Registry_dto.entry_detail )
  Spec.wire
(** Create an entry. *)

val get_project_registry_entry :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.entry_detail )
  Spec.wire_no_body
(** Get an entry. *)

val update_project_registry_entry :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.update_request,
    Entry.t )
  Spec.wire
(** Update an entry. *)

val delete_project_registry_entry :
  unit -> (Project_id.t -> Entry_id.t -> 'r, 'r, 'ret, unit) Spec.wire_no_body
(** Delete an entry. *)

val list_project_registry_versions :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Entry_version.t list,
    Registry_dto.version_summary list )
  Spec.no_body
(** List versions. *)

val save_project_registry_version :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.save_request,
    Registry_dto.save_response )
  Spec.wire
(** Save a version. *)

val get_project_registry_version :
  unit ->
  ( Project_id.t -> Entry_id.t -> int -> 'r,
    'r,
    'ret,
    Entry_version.t,
    Registry_dto.version )
  Spec.no_body
(** Get a version. *)

val resolve_project_registry_entry :
  unit ->
  ( Project_id.t -> Entry_id.t -> Tag_name.t option -> 'r,
    'r,
    'ret,
    Entry_version.t,
    Registry_dto.version )
  Spec.no_body
(** Resolve an entry. *)

val assign_project_registry_tag :
  unit ->
  ( Project_id.t -> Entry_id.t -> Tag_name.t -> 'r,
    'r,
    'ret,
    Registry_dto.assign_request,
    int,
    Registry_dto.entry_detail )
  Spec.wire_response
(** Assign a tag. *)

val unassign_project_registry_tag :
  unit ->
  ( Project_id.t -> Entry_id.t -> Tag_name.t -> 'r,
    'r,
    'ret,
    Registry_dto.entry_detail )
  Spec.wire_no_body
(** Unassign a tag. *)

val list_project_activity :
  unit ->
  ( Project_id.t -> Pagination.t -> 'r,
    'r,
    'ret,
    Activity.t list,
    Registry_dto.activity list )
  Spec.no_body
(** Project activity. *)

val list_entry_activity :
  unit ->
  ( Project_id.t -> Entry_id.t -> Pagination.t -> 'r,
    'r,
    'ret,
    Activity.t list,
    Registry_dto.activity list )
  Spec.no_body
(** Entry activity. *)

val list_entry_comments :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Entry_comment.t list,
    Registry_dto.comment list )
  Spec.no_body
(** List comments. *)

val create_entry_comment :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.create_comment_request,
    Registry_dto.create_comment_input,
    Entry_comment.t,
    Registry_dto.comment )
  Spec.with_body
(** Create a comment. *)

val update_entry_comment :
  unit ->
  ( Project_id.t -> int64 -> 'r,
    'r,
    'ret,
    Registry_dto.update_comment_request,
    Registry_dto.update_comment_input,
    Entry_comment.t,
    Registry_dto.comment )
  Spec.with_body
(** Update a comment. *)

val delete_entry_comment :
  unit -> (Project_id.t -> int64 -> 'r, 'r, 'ret, unit) Spec.wire_no_body
(** Delete a comment. *)

val resolve_entry_comment :
  unit ->
  ( Project_id.t -> int64 -> 'r,
    'r,
    'ret,
    Entry_comment.t,
    Registry_dto.comment )
  Spec.no_body
(** Resolve a comment. *)

val unresolve_entry_comment :
  unit ->
  ( Project_id.t -> int64 -> 'r,
    'r,
    'ret,
    Entry_comment.t,
    Registry_dto.comment )
  Spec.no_body
(** Unresolve a comment. *)

val add_entry_owner :
  unit ->
  ( Project_id.t -> Entry_id.t -> User_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.entry_detail )
  Spec.wire_no_body
(** Add an owner. *)

val remove_entry_owner :
  unit ->
  ( Project_id.t -> Entry_id.t -> User_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.entry_detail )
  Spec.wire_no_body
(** Remove an owner. *)

val watch_entry :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.entry_detail )
  Spec.wire_no_body
(** Watch an entry. *)

val unwatch_entry :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.entry_detail )
  Spec.wire_no_body
(** Unwatch an entry. *)

val star_entry :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.entry_detail )
  Spec.wire_no_body
(** Star an entry. *)

val unstar_entry :
  unit ->
  ( Project_id.t -> Entry_id.t -> 'r,
    'r,
    'ret,
    Registry_dto.entry_detail )
  Spec.wire_no_body
(** Unstar an entry. *)

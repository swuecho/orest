type t =
  | View
  | Create_entry
  | Edit_entry
  | Delete_entry
  | Move_tag
  | Move_protected_tag
  | Manage_tags
  | Manage_members
  | Manage_project
  | Manage_team
      (** A named operation that a role may or may not be allowed to perform. *)

val all : t list
val to_string : t -> string
val equal : t -> t -> bool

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

let all =
  [
    View;
    Create_entry;
    Edit_entry;
    Delete_entry;
    Move_tag;
    Move_protected_tag;
    Manage_tags;
    Manage_members;
    Manage_project;
    Manage_team;
  ]

let to_string = function
  | View -> "view"
  | Create_entry -> "create_entry"
  | Edit_entry -> "edit_entry"
  | Delete_entry -> "delete_entry"
  | Move_tag -> "move_tag"
  | Move_protected_tag -> "move_protected_tag"
  | Manage_tags -> "manage_tags"
  | Manage_members -> "manage_members"
  | Manage_project -> "manage_project"
  | Manage_team -> "manage_team"

let equal left right = left = right

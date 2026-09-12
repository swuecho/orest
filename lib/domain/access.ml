(** The pure role/capability matrix. Authorization decisions are made here and enforced
    by the application services. *)

let allows (role : Team_role.t) (capability : Capability.t) =
  match capability with
  | Capability.View -> true
  | Capability.Create_entry | Capability.Edit_entry | Capability.Move_tag ->
      Team_role.rank role >= Team_role.rank Team_role.Member
  | Capability.Delete_entry | Capability.Move_protected_tag | Capability.Manage_tags
  | Capability.Manage_members ->
      Team_role.rank role >= Team_role.rank Team_role.Admin
  | Capability.Manage_project | Capability.Manage_team ->
      Team_role.equal role Team_role.Owner

(** Minimal, non-sensitive view of a user used for display in the UI. *)
type t = {
  id : User_id.t;
  username : Username.t;
  image : string option;
}

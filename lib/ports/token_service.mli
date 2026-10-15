(** Issuing and verifying bearer tokens. *)

type t = { issue : User_id.t -> string; verify : string -> User_id.t option }

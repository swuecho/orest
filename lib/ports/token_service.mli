(** Issuing and verifying bearer tokens. *)

type t = private { issue : User_id.t -> string; verify : string -> User_id.t option }

val create : issue:(User_id.t -> string) -> verify:(string -> User_id.t option) -> t

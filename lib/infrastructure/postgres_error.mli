(** Translation from Caqti/PostgreSQL errors to stable application failures. *)

val to_app_error : operation:string -> Caqti_error.t -> App_error.t

val known_conflict :
  constraints:(string * string) list -> App_error.t -> App_error.t
(** Maps a known database constraint name to [App_error.Conflict resource]. *)

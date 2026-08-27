type t = { profile : Realworld_profile.t; following : bool }
(** A profile as observed by a particular viewer. [following] is deliberately kept
    outside the domain entity because it depends on who made the query. *)

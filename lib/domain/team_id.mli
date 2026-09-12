type t
(** An opaque team identifier. *)

val of_int64 : int64 -> t
val to_int64 : t -> int64
val equal : t -> t -> bool

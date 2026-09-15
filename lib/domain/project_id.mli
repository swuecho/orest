type t
(** An opaque project identifier. *)

val of_int64 : int64 -> t
val to_int64 : t -> int64
val equal : t -> t -> bool
val to_yojson : t -> Yojson.Safe.t
val of_yojson : Yojson.Safe.t -> (t, string) result

val t_openapi_schema : Yojson.Safe.t
(** Wire codec for the branded [ProjectId] component. *)

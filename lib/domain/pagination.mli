(** A validated article-list page request. *)

module Limit : sig
  type t

  val of_int32 : int32 -> (t, string) result
  val to_int32 : t -> int32
  val default : t
end

module Offset : sig
  type t

  val of_int32 : int32 -> (t, string) result
  val to_int32 : t -> int32
  val zero : t
end

type t

val make : limit:Limit.t -> offset:Offset.t -> t
val default : t
val limit : t -> Limit.t
val offset : t -> Offset.t

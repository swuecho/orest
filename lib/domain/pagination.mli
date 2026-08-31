(** A validated article-list page request. *)

module Limit : sig
  type t

  val parse : string -> (t, string) result
  val of_int32 : int32 -> (t, string) result
  val default : t
end

module Offset : sig
  type t

  val parse : string -> (t, string) result
  val of_int32 : int32 -> (t, string) result
  val zero : t
end

type t

val make : limit:Limit.t -> offset:Offset.t -> t
val default : t
val limit : t -> int32
val offset : t -> int32

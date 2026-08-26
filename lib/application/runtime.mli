(** Explicit runtime capabilities used by application services. *)

module Randomness : sig
  type t

  val create : bytes:(int -> string) -> t
  val bytes : t -> int -> string
end

(** Explicit runtime capabilities used by application services. *)

module Clock : sig
  type t

  val create : now:(unit -> float) -> t
  val now : t -> float
end

module Randomness : sig
  type t

  val create : bytes:(int -> string) -> t
  val bytes : t -> int -> string
end

module Password_hashing : sig
  type t

  val create : hash:(string -> string) -> verify:(password:string -> string -> bool) -> t
  val hash : t -> string -> string
  val verify : t -> password:string -> string -> bool
end

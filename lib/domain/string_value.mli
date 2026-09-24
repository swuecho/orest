(** Validated string values built from a shared rule set. *)

module type Rules = sig
  val trim : bool
  val minimum_length : int
end

module Make (_ : Rules) : sig
  type t

  val parse : string -> (t, string) result
  val compare : t -> t -> int
  val to_string : t -> string
end

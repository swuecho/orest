type t =
  | Owner
  | Admin
  | Member
  | Viewer
      (** A member's role in a team or on a project, ordered
          [Viewer < Member < Admin < Owner]. *)

val all : t list
val to_string : t -> string
val of_string : string -> (t, string) result
val rank : t -> int
val max : t -> t -> t
val equal : t -> t -> bool
val compare : t -> t -> int

(** Tags and an error policy shared by a group of endpoints. *)

type t

val make : ?tags:string list -> ?policy:Policy.t -> unit -> t
(** Endpoint [tags] and [policy] override the group values (tags replace, not append;
    [[]] clears them). A shared path prefix is written with {!val:Route.scope}, and
    authentication is always explicit on each endpoint. *)

module Internal : sig
  val tags : t option -> string list option -> string list
  (** The endpoint's tags, else the group's, else none. *)

  val policy : t option -> Policy.t option -> Policy.t
  (** The endpoint's policy, else the group's, else the default {!Policy.make}. *)
end

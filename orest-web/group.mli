(** A shared route prefix, tags, and an error policy for endpoints. *)

type t

val make : ?prefix:string list -> ?tags:string list -> ?policy:Policy.t -> unit -> t
(** [prefix] is a list of literal segments, validated at construction. Endpoint [tags]
    and [policy] override the group values (tags replace, not append; [[]] clears them).
    Authentication is always explicit on each endpoint. A parameterized prefix uses
    {!val:Route.scope} instead. *)

module Internal : sig
  val merge :
    t option ->
    string list option ->
    Policy.t option ->
    ('handler, 'result) Route.t ->
    string list option * Policy.t option * ('handler, 'result) Route.t
end

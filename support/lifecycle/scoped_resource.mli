(** A resource whose successful acquisition is paired with guaranteed release. *)

type ('resource, 'error) t

val make :
  acquire:(unit -> ('resource, 'error) result Lwt.t) ->
  release:('resource -> unit Lwt.t) ->
  ('resource, 'error) t

val use :
  ('resource, 'error) t ->
  ('resource -> ('value, 'error) result Lwt.t) ->
  ('value, 'error) result Lwt.t
(** [use resource operation] releases an acquired resource after [operation] succeeds,
    returns a typed error, raises, or is cancelled. A failed acquisition is returned
    without running the release action. *)

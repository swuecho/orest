(** A transaction lifecycle with explicit commit and rollback. *)

val run :
  start:(unit -> (unit, 'error) result Lwt.t) ->
  commit:(unit -> (unit, 'error) result Lwt.t) ->
  rollback:(unit -> (unit, 'error) result Lwt.t) ->
  (unit -> ('value, 'error) result Lwt.t) ->
  ('value, 'error) result Lwt.t
(** Starts once, commits only after a successful operation, and otherwise attempts
    rollback, including on exceptions, cancellation, and commit failure. A failed start
    does not run the operation or rollback. Cleanup is awaited. A rollback error
    replaces a typed operation/commit error; an exception still propagates. *)

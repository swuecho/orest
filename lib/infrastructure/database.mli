(** Shared PostgreSQL connection-pool and transaction infrastructure. *)

type t
type connection = (module Caqti_lwt.CONNECTION)

val connect_uri : string -> (t, Repository_error.t) result
val connect_uri_exn : string -> t
val close : t -> unit Lwt.t
val pool_size : t -> int

val with_connection :
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  ('a, Repository_error.t) result Lwt.t

val with_transaction :
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  ('a, Repository_error.t) result Lwt.t

val readiness : t -> (unit, Repository_error.t) result Lwt.t

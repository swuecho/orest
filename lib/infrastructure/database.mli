(** Shared PostgreSQL connection-pool and transaction infrastructure. *)

type t
type connection = (module Caqti_lwt.CONNECTION)

val connect_uri : string -> (t, App_error.t) result
val close : t -> unit Lwt.t
val pool_size : t -> int

val with_connection :
  operation:string ->
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  ('a, App_error.t) result Lwt.t

val execute :
  t ->
  string * (connection -> 'params -> ('result, Caqti_error.t) result Lwt.t) ->
  'params ->
  ('result, App_error.t) result Lwt.t

val with_transaction :
  operation:string ->
  t ->
  (connection -> ('a, Caqti_error.t) result Lwt.t) ->
  ('a, App_error.t) result Lwt.t

val readiness : t -> (unit, App_error.t) result Lwt.t

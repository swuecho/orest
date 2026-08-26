(** Tracks in-flight requests while a Dream server shuts down. *)

type t

val create : unit -> t
val middleware : t -> Dream.middleware
val begin_shutdown : t -> unit
val await_drained : t -> unit Lwt.t

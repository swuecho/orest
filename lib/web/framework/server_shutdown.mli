(** Tracks in-flight requests while a Dream server shuts down. *)

type t

val create : unit -> t
val middleware : t -> Dream.middleware
val begin_shutdown : t -> unit

val await_drained : t -> unit Lwt.t
(** Resolves once shutdown has begun and no requests are active. Never times out. *)

val await_drained_within : timeout:float -> t -> [ `Drained | `Timed_out ] Lwt.t
(** Like [await_drained], but gives up after [timeout] seconds. On [`Timed_out] the
    caller decides what to do with the requests still counted by [active_requests]; this
    module never cancels them. *)

val active_requests : t -> int

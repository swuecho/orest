(** The asynchronous, fallible computation used at application boundaries. *)

type 'a t = ('a, App_error.t) result Lwt.t

val return : 'a -> 'a t
val fail : App_error.t -> 'a t
val of_result : ('a, App_error.t) result -> 'a t
val map : ('a -> 'b) -> 'a t -> 'b t
val map_error : (App_error.t -> App_error.t) -> 'a t -> 'a t
val bind : 'a t -> ('a -> 'b t) -> 'b t
val both : 'a t -> 'b t -> ('a * 'b) t

(** {2 Resilience}

    [retry] and [timeout] bound a computation. Both take an injectable [sleep] so tests
    stay deterministic; the default is [Lwt_unix.sleep]. *)

type schedule
(** Exponential backoff for {!retry}. *)

val schedule :
  ?attempts:int ->
  ?initial_delay:float ->
  ?backoff:float ->
  ?max_delay:float ->
  unit ->
  schedule
(** [schedule ()] defaults to 3 total attempts, 0.1s before the second, a 2.0
    multiplier, and a 5.0s cap. Raises [Invalid_argument] for [attempts < 1], a negative
    delay, or [backoff < 1]. *)

val retryable : App_error.t -> bool
(** [true] for the infrastructure failures worth retrying: [Unavailable] and [Timeout].
    [Constraint_violation], [Unexpected], and expected application errors are not. *)

val retry : ?schedule:schedule -> ?sleep:(float -> unit Lwt.t) -> (unit -> 'a t) -> 'a t
(** [retry computation] runs [computation ()] again after a {!retryable} failure, up to
    the schedule's attempts, sleeping between tries. The first success, the first
    non-retryable failure, or the last attempt's failure is returned unchanged. The
    thunk is required because a promise is single-shot. *)

val timeout : ?sleep:(float -> unit Lwt.t) -> float -> 'a t -> 'a t
(** [timeout seconds computation] fails with an [Infrastructure_failure] of kind
    [Timeout] when [computation] does not settle within [seconds], cancelling it. Raises
    [Invalid_argument] when [seconds <= 0]. *)

module Syntax : sig
  val ( let* ) : 'a t -> ('a -> 'b t) -> 'b t
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and* ) : 'a t -> 'b t -> ('a * 'b) t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end

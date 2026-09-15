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

(** {2 Deadlines}

    A deadline is an absolute Unix time carried implicitly by the current Lwt fiber. The
    server sets one per request inside {!run_with_deadline}; anything created while it
    is in scope — a database query, an outbound call — reads the remaining budget with
    {!remaining} and bounds itself with {!within_deadline}, so a single request deadline
    reaches code that never sees the request. The value is scoped like {!Lwt.with_value}
    and restored when the scope returns. *)

val current_deadline : unit -> float option
(** The absolute deadline of the current fiber, if any. *)

val remaining : unit -> float option
(** Seconds left before {!current_deadline}, if a deadline is set. The result may be
    zero or negative, meaning the deadline has already passed. *)

val run_with_deadline : float -> (unit -> 'a) -> 'a
(** [run_with_deadline deadline f] runs [f ()] with [deadline] as the fiber's deadline,
    restoring the previous deadline afterwards. The thunk is what makes the deadline
    reach an eagerly-created [Lwt] computation; see the note above. *)

val within_deadline : ?sleep:(float -> unit Lwt.t) -> 'a t -> 'a t
(** [within_deadline computation] bounds [computation] by the current fiber's remaining
    budget. With no deadline it returns [computation] unchanged; with an exhausted
    deadline it fails at once with a [Timeout] [Infrastructure_failure]. [sleep] is
    injectable for tests. *)

module Syntax : sig
  val ( let* ) : 'a t -> ('a -> 'b t) -> 'b t
  val ( let+ ) : 'a t -> ('a -> 'b) -> 'b t
  val ( and* ) : 'a t -> 'b t -> ('a * 'b) t
  val ( and+ ) : 'a t -> 'b t -> ('a * 'b) t
end

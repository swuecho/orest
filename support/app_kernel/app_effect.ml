type 'a t = ('a, App_error.t) result Lwt.t

let return value = Lwt.return (Ok value)
let fail error = Lwt.return (Error error)
let of_result result = Lwt.return result
let map f computation = Lwt.map (Result.map f) computation
let map_error f computation = Lwt.map (Result.map_error f) computation

let bind computation continue =
  Lwt.bind computation (function
    | Ok value -> continue value
    | Error _ as error -> Lwt.return error)

let both left right = bind left (fun left -> map (fun right -> (left, right)) right)

type schedule = {
  attempts : int;
  initial_delay : float;
  backoff : float;
  max_delay : float;
}

let schedule ?(attempts = 3) ?(initial_delay = 0.1) ?(backoff = 2.0) ?(max_delay = 5.0)
    () =
  if attempts < 1 then invalid_arg "App_effect.schedule: attempts must be at least 1";
  if initial_delay < 0. then
    invalid_arg "App_effect.schedule: initial_delay must not be negative";
  if backoff < 1. then invalid_arg "App_effect.schedule: backoff must be at least 1";
  if max_delay < 0. then
    invalid_arg "App_effect.schedule: max_delay must not be negative";
  { attempts; initial_delay; backoff; max_delay }

let retryable = function
  | App_error.Infrastructure_failure
      { kind = App_error.Unavailable | App_error.Timeout; _ } ->
      true
  | _ -> false

(* Retry only transient infrastructure failures; a constraint violation or an expected
   application error will fail the same way again. The thunk reruns the computation, and
   the next delay grows by [backoff] up to [max_delay]. *)
let retry ?(schedule = schedule ()) ?(sleep = Lwt_unix.sleep) computation =
  let rec attempt count delay =
    Lwt.bind (computation ()) (function
      | Ok _ as ok -> Lwt.return ok
      | Error error when count < schedule.attempts && retryable error ->
          Lwt.bind (sleep delay) (fun () ->
              attempt (count + 1)
                (Float.min schedule.max_delay (delay *. schedule.backoff)))
      | Error _ as error -> Lwt.return error)
  in
  attempt 1 schedule.initial_delay

(* [Lwt.pick] resolves with the first side and cancels the other, so a slow computation
   does not keep running after its deadline (nor the timer after it succeeds). *)
let timeout ?(sleep = Lwt_unix.sleep) seconds computation =
  if seconds <= 0. then invalid_arg "App_effect.timeout: seconds must be positive";
  let expired =
    Lwt.bind (sleep seconds) (fun () ->
        Lwt.return
          (Error
             (App_error.infrastructure_failure ~component:"effect" ~operation:"timeout"
                ~kind:App_error.Timeout
                ~diagnostic:(Printf.sprintf "timed out after %.3fs" seconds))))
  in
  Lwt.pick [ computation; expired ]

(* A per-fiber absolute deadline, read through Lwt's callback-argument map. [Lwt.get] is
   only meaningful inside {!run_with_deadline}, which is exactly the request scope. *)
let deadline_key : float Lwt.key = Lwt.new_key ()
let current_deadline () = Lwt.get deadline_key

let remaining () =
  Option.map (fun deadline -> deadline -. Unix.gettimeofday ()) (current_deadline ())

let run_with_deadline deadline f = Lwt.with_value deadline_key (Some deadline) f

let deadline_failure seconds =
  App_error.infrastructure_failure ~component:"effect" ~operation:"deadline"
    ~kind:App_error.Timeout
    ~diagnostic:(Printf.sprintf "deadline passed %.3fs ago" (-.seconds))

let within_deadline ?(sleep = Lwt_unix.sleep) computation =
  match remaining () with
  | None -> computation
  | Some seconds when seconds <= 0. -> fail (deadline_failure seconds)
  | Some seconds -> timeout ~sleep seconds computation

module Syntax = struct
  let ( let* ) = bind
  let ( let+ ) computation f = map f computation
  let ( and* ) = both
  let ( and+ ) = both
end

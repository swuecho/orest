type t = {
  mutable active_requests : int;
  mutable shutting_down : bool;
  drained : unit Lwt.t;
  signal_drained : unit Lwt.u;
}

let create () =
  let drained, signal_drained = Lwt.wait () in
  { active_requests = 0; shutting_down = false; drained; signal_drained }

let notify_if_drained tracker =
  if
    tracker.shutting_down && tracker.active_requests = 0
    && Lwt.is_sleeping tracker.drained
  then Lwt.wakeup_later tracker.signal_drained ()

let middleware tracker inner request =
  tracker.active_requests <- tracker.active_requests + 1;
  Lwt.finalize
    (fun () -> inner request)
    (fun () ->
      tracker.active_requests <- tracker.active_requests - 1;
      notify_if_drained tracker;
      Lwt.return_unit)

let begin_shutdown tracker =
  tracker.shutting_down <- true;
  notify_if_drained tracker

let await_drained tracker = tracker.drained
let active_requests tracker = tracker.active_requests

let await_drained_within ~timeout tracker =
  Lwt.pick
    [
      Lwt.map (fun () -> `Drained) tracker.drained;
      Lwt.map (fun () -> `Timed_out) (Lwt_unix.sleep timeout);
    ]

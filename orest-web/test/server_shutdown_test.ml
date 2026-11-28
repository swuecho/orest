open OUnit2

let test_waits_for_active_request _ =
  let tracker = Server_shutdown.create () in
  let finish_request, signal_finish = Lwt.wait () in
  let handler _request =
    let open Lwt.Syntax in
    let* () = finish_request in
    Lwt.return (Http.empty `OK)
  in
  let request = Http.request () in
  let active = Server_shutdown.middleware tracker handler request in
  Server_shutdown.begin_shutdown tracker;
  assert_bool "shutdown should wait for the active request"
    (Lwt.is_sleeping (Server_shutdown.await_drained tracker));
  Lwt.wakeup_later signal_finish ();
  let _response, () =
    Lwt.both active (Server_shutdown.await_drained tracker) |> Lwt_main.run
  in
  assert_bool "shutdown should finish after the request"
    (not (Lwt.is_sleeping (Server_shutdown.await_drained tracker)))

let test_no_active_requests _ =
  let tracker = Server_shutdown.create () in
  Server_shutdown.begin_shutdown tracker;
  Lwt_main.run (Server_shutdown.await_drained tracker);
  assert_bool "shutdown should finish immediately without active requests"
    (not (Lwt.is_sleeping (Server_shutdown.await_drained tracker)))

let test_bounded_wait _ =
  let tracker = Server_shutdown.create () in
  let never_finishes, _never_signalled = Lwt.wait () in
  let handler _request =
    let open Lwt.Syntax in
    let* () = never_finishes in
    Lwt.return (Http.empty `OK)
  in
  let _active = Server_shutdown.middleware tracker handler (Http.request ()) in
  Server_shutdown.begin_shutdown tracker;
  assert_equal `Timed_out
    (Server_shutdown.await_drained_within ~timeout:0.01 tracker |> Lwt_main.run);
  assert_equal 1 (Server_shutdown.active_requests tracker);
  let idle = Server_shutdown.create () in
  Server_shutdown.begin_shutdown idle;
  assert_equal `Drained
    (Server_shutdown.await_drained_within ~timeout:1. idle |> Lwt_main.run)

let suite =
  "server shutdown"
  >::: [
         "waits for active request" >:: test_waits_for_active_request;
         "no active requests" >:: test_no_active_requests;
         "bounded wait" >:: test_bounded_wait;
       ]

let () = run_test_tt_main suite

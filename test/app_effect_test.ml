open OUnit2

let run computation = Lwt_main.run computation

let return_and_map _context =
  App_effect.return 20 |> App_effect.map (( + ) 22) |> run |> assert_equal (Ok 42)

let bind_short_circuits _context =
  let continued = ref false in
  let computation =
    App_effect.bind (App_effect.fail App_error.Unauthorized) (fun () ->
        continued := true;
        App_effect.return ())
  in
  assert_equal (Error App_error.Unauthorized) (run computation);
  assert_equal false !continued

let syntax_composes _context =
  let open App_effect.Syntax in
  let computation =
    let* left = App_effect.return 20 in
    let+ right = App_effect.return 22 in
    left + right
  in
  assert_equal (Ok 42) (run computation)

let infrastructure kind =
  App_error.infrastructure_failure ~component:"postgresql" ~operation:"entries.list"
    ~kind ~diagnostic:"connection refused"

let unavailable = infrastructure App_error.Unavailable
let unexpected = infrastructure App_error.Unexpected

(* A sleep that returns at once keeps retry tests instant; a promise that never resolves
   lets a timeout test observe the deadline without a real delay. *)
let no_sleep _ = Lwt.return_unit
let never _seconds = fst (Lwt.wait ())

let retryable_classifies_failures _ =
  assert_bool "unavailable is retryable" (App_effect.retryable unavailable);
  assert_bool "timeout is retryable"
    (App_effect.retryable (infrastructure App_error.Timeout));
  assert_bool "unexpected is not retryable" (not (App_effect.retryable unexpected));
  assert_bool "validation is not retryable"
    (not (App_effect.retryable (App_error.invalid "field" "is invalid")));
  assert_bool "conflict is not retryable"
    (not (App_effect.retryable (App_error.Conflict "email")))

let retry_succeeds_after_transient_failures _ =
  let attempts = ref 0 in
  let computation () =
    incr attempts;
    if !attempts < 3 then App_effect.fail unavailable else App_effect.return "ok"
  in
  let result =
    App_effect.retry
      ~schedule:(App_effect.schedule ~attempts:3 ())
      ~sleep:no_sleep computation
  in
  assert_equal (Ok "ok") (run result);
  assert_equal 3 !attempts

let retry_returns_the_first_success _ =
  let attempts = ref 0 in
  let result =
    App_effect.retry ~sleep:no_sleep (fun () ->
        incr attempts;
        App_effect.return 7)
  in
  assert_equal (Ok 7) (run result);
  assert_equal 1 !attempts

let retry_stops_on_a_non_retryable_failure _ =
  let attempts = ref 0 in
  let result =
    App_effect.retry ~sleep:no_sleep (fun () ->
        incr attempts;
        App_effect.fail unexpected)
  in
  assert_equal (Error unexpected) (run result);
  assert_equal 1 !attempts

let retry_returns_the_last_failure_when_exhausted _ =
  let attempts = ref 0 in
  let result =
    App_effect.retry ~schedule:(App_effect.schedule ~attempts:2 ()) ~sleep:no_sleep
      (fun () ->
        incr attempts;
        App_effect.fail unavailable)
  in
  assert_equal (Error unavailable) (run result);
  assert_equal 2 !attempts

let timeout_returns_a_settled_value _ =
  let result = App_effect.timeout ~sleep:never 5. (App_effect.return 42) in
  assert_equal (Ok 42) (run result)

let timeout_fails_when_the_deadline_passes _ =
  match run (App_effect.timeout ~sleep:no_sleep 5. (never 0.)) with
  | Error (App_error.Infrastructure_failure { kind = App_error.Timeout; _ }) -> ()
  | Ok _ -> assert_failure "expected a timeout"
  | Error error ->
      assert_failure
        ("expected a timeout, got "
        ^ App_error.infrastructure_kind_name
            (match error with
            | App_error.Infrastructure_failure failure -> failure.kind
            | _ -> App_error.Unexpected))

let schedule_rejects_invalid_values _ =
  assert_raises (Invalid_argument "App_effect.schedule: attempts must be at least 1")
    (fun () -> App_effect.schedule ~attempts:0 ());
  assert_raises (Invalid_argument "App_effect.schedule: backoff must be at least 1")
    (fun () -> App_effect.schedule ~backoff:0.5 ())

(* Deadlines are read through Lwt's implicit callback-argument map, so they must survive
   a bind and be restored when the scope returns. *)
let deadline_is_scoped_and_nests _ =
  assert_equal None (App_effect.current_deadline ());
  let outer = ref None and inner = ref None and after = ref None in
  let computation =
    App_effect.run_with_deadline 2000.0 (fun () ->
        let open App_effect.Syntax in
        let* _ = App_effect.return () in
        outer := App_effect.current_deadline ();
        let* () =
          App_effect.run_with_deadline 1000.0 (fun () ->
              App_effect.return (inner := App_effect.current_deadline ()))
        in
        let* _ = App_effect.return () in
        after := App_effect.current_deadline ();
        App_effect.return ())
  in
  assert_equal (Ok ()) (run computation);
  assert_equal (Some 2000.0) !outer;
  assert_equal (Some 1000.0) !inner;
  assert_equal (Some 2000.0) !after;
  assert_equal None (App_effect.current_deadline ())

let within_deadline_without_a_deadline_is_identity _ =
  assert_equal (Ok 7) (run (App_effect.within_deadline (App_effect.return 7)))

let within_deadline_fails_at_once_when_expired _ =
  let result =
    App_effect.run_with_deadline
      (Unix.gettimeofday () -. 1.0)
      (fun () -> App_effect.within_deadline ~sleep:no_sleep (App_effect.return 7))
  in
  match run result with
  | Error (App_error.Infrastructure_failure { kind = App_error.Timeout; _ }) -> ()
  | Ok _ -> assert_failure "expected an expired deadline to fail"
  | Error _ -> assert_failure "expected a Timeout infrastructure failure"

let within_deadline_cancels_a_slow_computation _ =
  let finalized = ref false in
  (* [Lwt.task] is cancellable; [Lwt.wait] would ignore the cancellation [Lwt.pick]
     performs below. *)
  let slow =
    Lwt.finalize
      (fun () -> fst (Lwt.task ()))
      (fun () ->
        finalized := true;
        Lwt.return_unit)
  in
  let result =
    App_effect.run_with_deadline
      (Unix.gettimeofday () +. 10.0)
      (fun () -> App_effect.within_deadline ~sleep:no_sleep slow)
  in
  (match run result with
  | Error (App_error.Infrastructure_failure { kind = App_error.Timeout; _ }) -> ()
  | _ -> assert_failure "expected the deadline to cancel the computation");
  assert_bool "cancelling runs the computation's finalizer" !finalized

let timeout_cancels_the_losing_computation _ =
  let finalized = ref false in
  (* [Lwt.task] is cancellable; [Lwt.wait] would ignore the cancellation [Lwt.pick]
     performs below. *)
  let slow =
    Lwt.finalize
      (fun () -> fst (Lwt.task ()))
      (fun () ->
        finalized := true;
        Lwt.return_unit)
  in
  (match run (App_effect.timeout ~sleep:no_sleep 5. slow) with
  | Error (App_error.Infrastructure_failure { kind = App_error.Timeout; _ }) -> ()
  | _ -> assert_failure "expected a timeout");
  assert_bool "timeout cancels the losing computation" !finalized

let () =
  run_test_tt_main
    ("app_effect"
    >::: [
           "return and map" >:: return_and_map;
           "bind short-circuits" >:: bind_short_circuits;
           "syntax composes" >:: syntax_composes;
           "retryable classifies failures" >:: retryable_classifies_failures;
           "retry succeeds after transient failures"
           >:: retry_succeeds_after_transient_failures;
           "retry returns the first success" >:: retry_returns_the_first_success;
           "retry stops on a non-retryable failure"
           >:: retry_stops_on_a_non_retryable_failure;
           "retry returns the last failure when exhausted"
           >:: retry_returns_the_last_failure_when_exhausted;
           "timeout returns a settled value" >:: timeout_returns_a_settled_value;
           "timeout fails when the deadline passes"
           >:: timeout_fails_when_the_deadline_passes;
           "schedule rejects invalid values" >:: schedule_rejects_invalid_values;
           "deadline is scoped and nests" >:: deadline_is_scoped_and_nests;
           "within_deadline without a deadline is identity"
           >:: within_deadline_without_a_deadline_is_identity;
           "within_deadline fails at once when expired"
           >:: within_deadline_fails_at_once_when_expired;
           "within_deadline cancels a slow computation"
           >:: within_deadline_cancels_a_slow_computation;
           "timeout cancels the losing computation"
           >:: timeout_cancels_the_losing_computation;
         ])

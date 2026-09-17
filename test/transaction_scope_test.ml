open OUnit2

let test_outcomes _ =
  let check start_result commit_result rollback_result operation_result expected events
      =
    let seen = ref [] in
    let step name result () =
      seen := !seen @ [ name ];
      Lwt.return result
    in
    let result =
      Lwt_main.run
        (Transaction_scope.run ~start:(step "start" start_result)
           ~commit:(step "commit" commit_result)
           ~rollback:(step "rollback" rollback_result)
           (step "operation" operation_result))
    in
    assert_equal expected result;
    assert_equal events !seen
  in
  check (Ok ()) (Ok ()) (Ok ()) (Ok 42) (Ok 42) [ "start"; "operation"; "commit" ];
  check (Error "start") (Ok ()) (Ok ()) (Ok 42) (Error "start") [ "start" ];
  check (Ok ()) (Ok ()) (Ok ()) (Error "business") (Error "business")
    [ "start"; "operation"; "rollback" ];
  check (Ok ()) (Error "commit") (Ok ()) (Ok 42) (Error "commit")
    [ "start"; "operation"; "commit"; "rollback" ];
  check (Ok ()) (Ok ()) (Error "rollback") (Error "business") (Error "rollback")
    [ "start"; "operation"; "rollback" ]

exception Broken

let test_exception _ =
  let rolled_back = ref false in
  assert_raises Broken (fun () ->
      Lwt_main.run
        (Transaction_scope.run
           ~start:(fun () -> Lwt.return (Ok ()))
           ~commit:(fun () -> Lwt.return (Ok ()))
           ~rollback:(fun () ->
             rolled_back := true;
             Lwt.return (Ok ()))
           (fun () -> Lwt.fail Broken)));
  assert_bool "exception rolls back" !rolled_back

let test_cancellation _ =
  let pending, _ = Lwt.task () in
  let cleanup, finish_cleanup = Lwt.wait () in
  let rolled_back = ref false in
  let committed = ref false in
  let transaction =
    Transaction_scope.run
      ~start:(fun () -> Lwt.return (Ok ()))
      ~commit:(fun () ->
        committed := true;
        Lwt.return (Ok ()))
      ~rollback:(fun () ->
        rolled_back := true;
        cleanup)
      (fun () -> pending)
  in
  Lwt.cancel transaction;
  assert_bool "rollback starts on cancellation" !rolled_back;
  assert_bool "transaction waits for rollback" (Lwt.is_sleeping transaction);
  Lwt.wakeup_later finish_cleanup (Ok ());
  assert_raises Lwt.Canceled (fun () -> Lwt_main.run transaction);
  assert_bool "cancelled work cannot commit" (not !committed)

let () =
  run_test_tt_main
    ("transaction scope"
    >::: [
           "outcomes" >:: test_outcomes;
           "exception" >:: test_exception;
           "cancellation" >:: test_cancellation;
         ])

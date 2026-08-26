open OUnit2

let run operation = Lwt_main.run operation

let test_release_after_success _ =
  let events = ref [] in
  let resource =
    Scoped_resource.make
      ~acquire:(fun () ->
        events := "acquire" :: !events;
        Lwt.return (Ok 42))
      ~release:(fun value ->
        events := ("release " ^ string_of_int value) :: !events;
        Lwt.return_unit)
  in
  let result =
    Scoped_resource.use resource (fun value ->
        events := ("use " ^ string_of_int value) :: !events;
        Lwt.return (Ok "done"))
    |> run
  in
  assert_equal (Ok "done") result;
  assert_equal [ "acquire"; "use 42"; "release 42" ] (List.rev !events)

let test_release_after_typed_error _ =
  let released = ref false in
  let resource =
    Scoped_resource.make
      ~acquire:(fun () -> Lwt.return (Ok ()))
      ~release:(fun () ->
        released := true;
        Lwt.return_unit)
  in
  let result =
    Scoped_resource.use resource (fun () -> Lwt.return (Error "failed")) |> run
  in
  assert_equal (Error "failed") result;
  assert_bool "release should run after a typed error" !released

let test_release_after_exception _ =
  let released = ref false in
  let resource =
    Scoped_resource.make
      ~acquire:(fun () -> Lwt.return (Ok ()))
      ~release:(fun () ->
        released := true;
        Lwt.return_unit)
  in
  assert_raises Exit (fun () ->
      Scoped_resource.use resource (fun () -> Lwt.fail Exit) |> run |> ignore);
  assert_bool "release should run after an exception" !released

let test_release_after_cancellation _ =
  let released = ref false in
  let never_finishes, _ = Lwt.task () in
  let resource =
    Scoped_resource.make
      ~acquire:(fun () -> Lwt.return (Ok ()))
      ~release:(fun () ->
        released := true;
        Lwt.return_unit)
  in
  let operation =
    Scoped_resource.use resource (fun () ->
        let open Lwt.Syntax in
        let+ () = never_finishes in
        Ok ())
  in
  Lwt.cancel operation;
  assert_raises Lwt.Canceled (fun () -> operation |> run |> ignore);
  assert_bool "release should run after cancellation" !released

let test_failed_acquisition_is_not_released _ =
  let released = ref false in
  let resource =
    Scoped_resource.make
      ~acquire:(fun () -> Lwt.return (Error "unavailable"))
      ~release:(fun () ->
        released := true;
        Lwt.return_unit)
  in
  let result =
    Scoped_resource.use resource (fun () -> Lwt.return (Ok ())) |> run
  in
  assert_equal (Error "unavailable") result;
  assert_bool "a resource that was not acquired must not be released" (not !released)

let suite =
  "scoped resource"
  >::: [
         "release after success" >:: test_release_after_success;
         "release after typed error" >:: test_release_after_typed_error;
         "release after exception" >:: test_release_after_exception;
         "release after cancellation" >:: test_release_after_cancellation;
         "failed acquisition" >:: test_failed_acquisition_is_not_released;
       ]

let () = run_test_tt_main suite

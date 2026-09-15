open OUnit2

let test_window _ =
  let limiter = Rate_limit.create ~limit:2 ~window_seconds:60. () in
  assert_equal (Ok ()) (Rate_limit.check ~now:0. limiter "a");
  assert_equal (Ok ()) (Rate_limit.check ~now:1. limiter "a");
  (match Rate_limit.check ~now:2. limiter "a" with
  | Error retry_after -> assert_equal 58 retry_after
  | Ok () -> assert_failure "expected the limit to be reached");
  assert_equal (Ok ()) (Rate_limit.check ~now:2. limiter "b");
  assert_equal (Ok ()) (Rate_limit.check ~now:61. limiter "a")

let test_middleware_answers_429 _ =
  let limiter = Rate_limit.create ~limit:1 ~window_seconds:60. () in
  let middleware = Rate_limit.middleware ~key:(fun _ -> Some "key") limiter in
  let handler = middleware (fun _request -> Dream.respond "ok") in
  let first = Lwt_main.run (handler (Dream.request "/x")) in
  assert_equal 200 (Dream.status first |> Dream.status_to_int);
  let second = Lwt_main.run (handler (Dream.request "/x")) in
  assert_equal 429 (Dream.status second |> Dream.status_to_int);
  assert_bool "Retry-After is set" (Option.is_some (Dream.header second "Retry-After"))

let test_no_key_is_not_limited _ =
  let limiter = Rate_limit.create ~limit:1 ~window_seconds:60. () in
  let middleware = Rate_limit.middleware ~key:(fun _ -> None) limiter in
  let handler = middleware (fun _request -> Dream.respond "ok") in
  for _ = 1 to 5 do
    let response = Lwt_main.run (handler (Dream.request "/x")) in
    assert_equal 200 (Dream.status response |> Dream.status_to_int)
  done

let suite =
  "rate limit"
  >::: [
         "window" >:: test_window;
         "middleware answers 429" >:: test_middleware_answers_429;
         "no key is not limited" >:: test_no_key_is_not_limited;
       ]

let () = run_test_tt_main suite

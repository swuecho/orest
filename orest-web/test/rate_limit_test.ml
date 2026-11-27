open OUnit2

(* The fixed-window limiter, and how it finds the client behind a trusted proxy. *)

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

let request_from ?(forwarded_for = []) client =
  let request =
    Dream.request
      ~headers:(List.map (fun value -> ("X-Forwarded-For", value)) forwarded_for)
      ""
  in
  Dream.set_client request client;
  request

let proxies = List.map Unix.inet_addr_of_string [ "127.0.0.1"; "::1"; "10.0.0.2" ]

let address ?trusted_proxies request =
  Rate_limit.client_address ?trusted_proxies request

let test_peer_address _ =
  assert_equal ~printer:Fun.id "203.0.113.7"
    (address (request_from "203.0.113.7:51234"));
  assert_equal ~printer:Fun.id "2001:db8::7"
    (address (request_from "[2001:db8::7]:51234"))

let test_forwarded_ignored_without_trust _ =
  let request = request_from ~forwarded_for:[ "198.51.100.1" ] "127.0.0.1:40000" in
  assert_equal ~printer:Fun.id "127.0.0.1" (address request);
  let untrusted_peer =
    request_from ~forwarded_for:[ "198.51.100.1" ] "203.0.113.7:40000"
  in
  assert_equal ~printer:Fun.id "203.0.113.7"
    (address ~trusted_proxies:proxies untrusted_peer)

let test_forwarded_from_trusted_proxy _ =
  let request = request_from ~forwarded_for:[ "198.51.100.1" ] "127.0.0.1:40000" in
  assert_equal ~printer:Fun.id "198.51.100.1" (address ~trusted_proxies:proxies request);
  let ipv6_proxy = request_from ~forwarded_for:[ "198.51.100.1" ] "[::1]:40000" in
  assert_equal ~printer:Fun.id "198.51.100.1"
    (address ~trusted_proxies:proxies ipv6_proxy)

let test_spoofed_entries_are_skipped _ =
  (* The client wrote 192.0.2.66; the proxy appended the address it actually saw. *)
  let request =
    request_from ~forwarded_for:[ "192.0.2.66, 198.51.100.1" ] "127.0.0.1:40000"
  in
  assert_equal ~printer:Fun.id "198.51.100.1" (address ~trusted_proxies:proxies request);
  let split_headers =
    request_from ~forwarded_for:[ "192.0.2.66"; "198.51.100.1" ] "127.0.0.1:40000"
  in
  assert_equal ~printer:Fun.id "198.51.100.1"
    (address ~trusted_proxies:proxies split_headers)

let test_proxy_chain _ =
  let request =
    request_from
      ~forwarded_for:[ "192.0.2.66, 198.51.100.1 , 10.0.0.2" ]
      "127.0.0.1:40000"
  in
  assert_equal ~printer:Fun.id "198.51.100.1" (address ~trusted_proxies:proxies request);
  let all_trusted = request_from ~forwarded_for:[ "10.0.0.2" ] "127.0.0.1:40000" in
  assert_equal ~printer:Fun.id "10.0.0.2" (address ~trusted_proxies:proxies all_trusted);
  let no_header = request_from "127.0.0.1:40000" in
  assert_equal ~printer:Fun.id "127.0.0.1" (address ~trusted_proxies:proxies no_header)

let test_clients_behind_proxy_are_limited_apart _ =
  let limiter = Rate_limit.create ~limit:1 ~window_seconds:60. () in
  let middleware =
    Rate_limit.middleware
      ~key:(fun request ->
        Some (Rate_limit.client_address ~trusted_proxies:proxies request))
      limiter
  in
  let handler = middleware (fun _request -> Dream.respond "ok") in
  let status forwarded_for =
    Lwt_main.run (handler (request_from ~forwarded_for "127.0.0.1:40000"))
    |> Dream.status |> Dream.status_to_int
  in
  assert_equal 200 (status [ "198.51.100.1" ]);
  assert_equal 200 (status [ "198.51.100.2" ]);
  assert_equal 429 (status [ "198.51.100.1" ]);
  (* Prepending a fresh address does not buy a new window. *)
  assert_equal 429 (status [ "192.0.2.99, 198.51.100.1" ])

let test_burst_over_sweep_threshold _ =
  let limiter = Rate_limit.create ~limit:1 ~window_seconds:60. () in
  let started = Unix.gettimeofday () in
  for i = 1 to 12_000 do
    assert_equal (Ok ()) (Rate_limit.check ~now:0. limiter (Printf.sprintf "k%d" i))
  done;
  let elapsed = Unix.gettimeofday () -. started in
  assert_bool
    (Printf.sprintf "12k unique keys took %.3fs (expected < 1.0s)" elapsed)
    (elapsed < 1.0);
  (* Once the window passes, expired keys are swept and allowed again. *)
  assert_equal (Ok ()) (Rate_limit.check ~now:61. limiter "k1")

let suite =
  "rate limit"
  >::: [
         "window" >:: test_window;
         "middleware answers 429" >:: test_middleware_answers_429;
         "no key is not limited" >:: test_no_key_is_not_limited;
         "peer address" >:: test_peer_address;
         "forwarded ignored without trust" >:: test_forwarded_ignored_without_trust;
         "forwarded from trusted proxy" >:: test_forwarded_from_trusted_proxy;
         "spoofed entries are skipped" >:: test_spoofed_entries_are_skipped;
         "proxy chain" >:: test_proxy_chain;
         "clients behind proxy are limited apart"
         >:: test_clients_behind_proxy_are_limited_apart;
         "burst over sweep threshold" >:: test_burst_over_sweep_threshold;
       ]

let () = run_test_tt_main suite

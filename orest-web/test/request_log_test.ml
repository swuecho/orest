open OUnit2

let contains haystack needle =
  let haystack_length = String.length haystack in
  let needle_length = String.length needle in
  let rec loop index =
    if index + needle_length > haystack_length then false
    else if String.equal (String.sub haystack index needle_length) needle then true
    else loop (index + 1)
  in
  loop 0

let formatted ?(color = false) ?(status = 200) ?(duration_ms = 0.4) ?(method_ = "GET")
    ?(target = "/health/live") () =
  Request_log.line ~color ~timestamp:"11:36:10.933" ~status ~duration_ms ~method_
    ~target ~request_id:"935f194c60bb9961" ~trace_id:"bd8d0cb6acd0bbc8ee8bf48b4fc49ea7"

let test_fields _ =
  let line = formatted () in
  assert_bool "starts with the timestamp"
    (String.starts_with ~prefix:"11:36:10.933  " line);
  assert_bool "the status is present" (contains line "200");
  assert_bool "the duration is present" (contains line "0.4ms");
  assert_bool "the ids come before the method"
    (contains line "req=935f194c60bb9961 trace=bd8d0cb6acd0bbc8ee8bf48b4fc49ea7  GET");
  assert_bool "the target is last"
    (String.ends_with ~suffix:("GET" ^ String.make 5 ' ' ^ "/health/live") line)

(* Dream's logger pads a fixed-width level and source column, which leaves a wide gap;
   this format has no run of more than a few spaces. *)
let test_no_column_gap _ =
  assert_bool "no fixed-width level/source column"
    (not (contains (formatted ()) (String.make 12 ' ')))

let test_color _ =
  assert_bool "a 5xx status is red"
    (contains (formatted ~color:true ~status:500 ()) "\027[31m");
  assert_bool "a 2xx status is green"
    (contains (formatted ~color:true ~status:200 ()) "\027[32m");
  assert_bool "no escape when color is off"
    (not (contains (formatted ~color:false ()) "\027["))

let suite =
  "request log"
  >::: [
         "fields and order" >:: test_fields;
         "no column gap" >:: test_no_column_gap;
         "status color" >:: test_color;
       ]

let () = run_test_tt_main suite

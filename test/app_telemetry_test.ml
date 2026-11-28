open OUnit2

let trace_id = "4bf92f3577b34da6a3ce929d0e0e4736"
let span_id = "00f067aa0ba902b7"

let test_traceparent_round_trip _ =
  let value = App_telemetry.traceparent ~trace_id ~parent_span_id:span_id in
  assert_equal ("00-" ^ trace_id ^ "-" ^ span_id ^ "-01") value;
  assert_equal (Some (trace_id, span_id)) (App_telemetry.parse_traceparent value)

let test_parse_rejects_invalid _ =
  let reject value = assert_equal None (App_telemetry.parse_traceparent value) in
  reject "garbage";
  reject ("00-" ^ trace_id ^ "-" ^ span_id);
  reject ("00-" ^ String.make 32 '0' ^ "-" ^ span_id ^ "-01");
  reject ("00-" ^ trace_id ^ "-" ^ String.make 16 '0' ^ "-01");
  reject ("ff-" ^ trace_id ^ "-" ^ span_id ^ "-01");
  reject ("00-" ^ trace_id ^ "-" ^ span_id ^ "-zz")

let test_start_with_parent _ =
  let span =
    App_telemetry.start_with_parent ~trace_id ~parent_span_id:span_id
      ~kind:App_telemetry.Server ~name:"ping" ~attributes:[]
  in
  assert_equal trace_id span.trace_id;
  assert_equal (Some span_id) span.parent_span_id;
  assert_equal 16 (String.length span.span_id)

let test_child_inherits_the_span _ =
  let parent =
    App_telemetry.start ~kind:App_telemetry.Server ~name:"p" ~attributes:[]
  in
  let child =
    App_telemetry.with_span parent (fun () ->
        App_telemetry.start ~kind:App_telemetry.Db ~name:"c" ~attributes:[])
  in
  assert_equal parent.trace_id child.trace_id;
  assert_equal (Some parent.span_id) child.parent_span_id;
  assert_equal
    (Some (parent.trace_id, parent.span_id))
    (App_telemetry.with_span parent (fun () -> App_telemetry.current_trace ()))

let suite =
  "app telemetry"
  >::: [
         "traceparent round trip" >:: test_traceparent_round_trip;
         "parse rejects invalid" >:: test_parse_rejects_invalid;
         "start with parent" >:: test_start_with_parent;
         "child inherits the span" >:: test_child_inherits_the_span;
       ]

let () = run_test_tt_main suite

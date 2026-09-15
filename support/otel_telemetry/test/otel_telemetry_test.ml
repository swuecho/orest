open OUnit2

let run = Lwt_main.run

let member key = function
  | `Assoc fields -> List.assoc key fields
  | _ -> assert_failure (key ^ " is not an object")

let only = function
  | [ item ] -> item
  | items ->
      assert_failure (Printf.sprintf "expected one item, got %d" (List.length items))

let test_encode _ =
  let span : App_telemetry.span =
    {
      name = "getEntry";
      kind = App_telemetry.Server;
      attributes = [ ("http.request.method", "GET") ];
      outcome = `Ok;
      start_time = 0.;
      duration = 1.5;
      trace_id = "0123456789abcdef0123456789abcdef";
      span_id = "0123456789abcdef";
      parent_span_id = None;
    }
  in
  let json = Otel_telemetry.encode ~service_name:"orest" [ span ] in
  let resource_span =
    only (match member "resourceSpans" json with `List l -> l | _ -> [])
  in
  let resource = member "resource" resource_span in
  let attribute =
    only (match member "attributes" resource with `List l -> l | _ -> [])
  in
  assert_equal (`String "service.name") (member "key" attribute);
  let scope_span =
    only (match member "scopeSpans" resource_span with `List l -> l | _ -> [])
  in
  let encoded = only (match member "spans" scope_span with `List l -> l | _ -> []) in
  assert_equal (`String "0123456789abcdef0123456789abcdef") (member "traceId" encoded);
  assert_equal (`String "0123456789abcdef") (member "spanId" encoded);
  assert_equal (`String "getEntry") (member "name" encoded);
  assert_equal (`Int 2) (member "kind" encoded);
  assert_equal (`String "0") (member "startTimeUnixNano" encoded);
  assert_equal (`String "1500000000") (member "endTimeUnixNano" encoded);
  assert_equal (`Assoc [ ("code", `Int 1) ]) (member "status" encoded)

let test_export_posts_to_the_collector _ =
  let captured = ref None in
  let transport (request : Api_client.request) =
    captured := Some request;
    Lwt.return
      (Ok ({ Api_client.status = 200; headers = []; body = "" } : Api_client.response))
  in
  let telemetry, shutdown =
    Otel_telemetry.exporter ~endpoint:"http://collector:4318/" ~service_name:"test"
      ~interval:60.0 ~transport ()
  in
  let span =
    App_telemetry.start ~kind:App_telemetry.Server ~name:"ping"
      ~attributes:[ ("k", "v") ]
  in
  run
    (App_telemetry.with_telemetry telemetry (fun () ->
         App_telemetry.finish span `Ok;
         Lwt.return_unit));
  run (shutdown ());
  match !captured with
  | None -> assert_failure "the exporter did not post"
  | Some request ->
      assert_equal "POST" request.method_;
      assert_equal "http://collector:4318/v1/traces" request.url;
      let body = Yojson.Safe.from_string (Option.get request.body) in
      let resource_span =
        only (match member "resourceSpans" body with `List l -> l | _ -> [])
      in
      let attribute =
        only
          (match member "attributes" (member "resource" resource_span) with
          | `List l -> l
          | _ -> [])
      in
      assert_equal (`String "service.name") (member "key" attribute);
      let scope_span =
        only (match member "scopeSpans" resource_span with `List l -> l | _ -> [])
      in
      let encoded =
        only (match member "spans" scope_span with `List l -> l | _ -> [])
      in
      assert_equal (`String span.trace_id) (member "traceId" encoded)

let suite =
  "otel telemetry"
  >::: [
         "encode" >:: test_encode;
         "export posts to the collector" >:: test_export_posts_to_the_collector;
       ]

let () = run_test_tt_main suite

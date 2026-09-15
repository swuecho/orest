open OUnit2

let string_schema = `Assoc [ ("type", `String "string") ]

let response =
  Endpoint.json_response ~description:"Ok"
    (Api_codec.Response.make ~schema:string_schema ~encode:Fun.id)

let endpoints =
  [
    Endpoint.Json.get
      Route.(root / "ping")
      (fun _context -> App_effect.return (`String "pong"))
      ~auth:Authentication.public ~summary:"Ping" ~operation_id:"ping" ~response;
    Endpoint.Json.get
      Route.(root / "boom")
      (fun _context -> App_effect.fail (App_error.Conflict "already exists"))
      ~auth:Authentication.public ~summary:"Boom" ~operation_id:"boom" ~response;
    Endpoint.Json.get
      Route.(root / "explode")
      (fun _context -> failwith "boom")
      ~auth:Authentication.public ~summary:"Explode" ~operation_id:"explode" ~response;
    Endpoint.Json.get
      Route.(root / "child")
      (fun _context ->
        let span =
          App_telemetry.start ~kind:App_telemetry.Db ~name:"db child" ~attributes:[]
        in
        App_telemetry.finish span `Ok;
        App_effect.return (`String "ok"))
      ~auth:Authentication.public ~summary:"Child" ~operation_id:"child" ~response;
  ]

let settings : Server.settings =
  {
    interface = "127.0.0.1";
    port = 0;
    cors_allow_origin = "*";
    cors = Server.default_cors;
    max_json_body_bytes = 4096;
    request_timeout_seconds = None;
    shutdown_timeout_seconds = 1.;
  }

let capture () =
  let spans = ref [] in
  ({ App_telemetry.on_span = (fun span -> spans := span :: !spans) }, spans)

let handler telemetry =
  Server.handler ~logger:false ~telemetry ~title:"Telemetry" settings
    ~shutdown:(Server_shutdown.create ()) endpoints

let test_server_span _ =
  let telemetry, spans = capture () in
  let reply = Http_harness.send (handler telemetry) "/ping?verbose=1" in
  assert_equal 200 reply.status;
  match !spans with
  | [ span ] ->
      assert_equal App_telemetry.Server span.kind;
      assert_equal "ping" span.name;
      assert_equal `Ok span.outcome;
      assert_equal (Some "ping") (List.assoc_opt "operation.id" span.attributes);
      assert_equal (Some "GET") (List.assoc_opt "http.request.method" span.attributes);
      assert_equal (Some "/ping") (List.assoc_opt "url.path" span.attributes);
      assert_equal (Some "200")
        (List.assoc_opt "http.response.status_code" span.attributes)
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

(* A client error (4xx) is not an OpenTelemetry span error, but a server fault is. *)
let test_server_fault_span _ =
  let telemetry, spans = capture () in
  let reply = Http_harness.send (handler telemetry) "/explode" in
  assert_equal 500 reply.status;
  match !spans with
  | [ span ] ->
      assert_equal (`Error "500") span.outcome;
      assert_equal (Some "explode") (List.assoc_opt "operation.id" span.attributes)
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

let test_client_error_is_not_a_span_error _ =
  let telemetry, spans = capture () in
  let reply = Http_harness.send (handler telemetry) "/boom" in
  assert_equal 409 reply.status;
  match !spans with
  | [ span ] -> assert_equal `Ok span.outcome
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

let test_router_fallback_has_no_operation _ =
  let telemetry, spans = capture () in
  assert_equal 404 (Http_harness.send (handler telemetry) "/nowhere").status;
  match !spans with
  | [ span ] ->
      assert_equal App_telemetry.Server span.kind;
      assert_equal None (List.assoc_opt "operation.id" span.attributes)
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

(* A span begun inside the handler inherits the request's trace and names the request
   span as its parent. *)
let test_child_span_links_to_the_request _ =
  let telemetry, spans = capture () in
  let reply = Http_harness.send (handler telemetry) "/child" in
  assert_equal 200 reply.status;
  match !spans with
  | [ server; child ] ->
      assert_equal App_telemetry.Server server.kind;
      assert_equal "child" server.name;
      assert_equal App_telemetry.Db child.kind;
      assert_equal "db child" child.name;
      assert_equal server.trace_id child.trace_id;
      assert_equal (Some server.span_id) child.parent_span_id;
      assert_bool "the child has its own span id"
        (not (String.equal server.span_id child.span_id))
  | spans ->
      assert_failure (Printf.sprintf "expected two spans, got %d" (List.length spans))

let suite =
  "telemetry"
  >::: [
         "server span" >:: test_server_span;
         "server fault span" >:: test_server_fault_span;
         "client error is not a span error" >:: test_client_error_is_not_a_span_error;
         "router fallback has no operation" >:: test_router_fallback_has_no_operation;
         "child span links to the request" >:: test_child_span_links_to_the_request;
       ]

let () = run_test_tt_main suite

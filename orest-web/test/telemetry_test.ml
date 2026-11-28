open OUnit2

let string_schema = `Assoc [ ("type", `String "string") ]

let response =
  Response.json ~description:"Ok"
    (Api_codec.Response.make ~schema:string_schema ~encode:Fun.id ~decode:Result.ok)

let endpoints =
  [
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Ping" ~operation_id:"ping" ~response
         ~security:Authentication.Security.public
         Route.(root / "ping"))
      (fun _ -> App_effect.return (`String "pong"));
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Item" ~operation_id:"getItem" ~response
         ~security:Authentication.Security.public
         Route.(root / "items" /: Route.param ~name:"id" Scalar_codec.id))
      (fun _id _ -> App_effect.return (`String "item"));
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Boom" ~operation_id:"boom" ~response
         ~security:Authentication.Security.public
         Route.(root / "boom"))
      (fun _ -> App_effect.fail (App_error.Conflict "already exists"));
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Explode" ~operation_id:"explode" ~response
         ~security:Authentication.Security.public
         Route.(root / "explode"))
      (fun _ -> failwith "boom");
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Child" ~operation_id:"child" ~response
         ~security:Authentication.Security.public
         Route.(root / "child"))
      (fun _ ->
        let span =
          App_telemetry.start ~kind:App_telemetry.Db ~name:"db child" ~attributes:[]
        in
        App_telemetry.finish span `Ok;
        App_effect.return (`String "ok"));
  ]

let settings : Server_settings.t =
  {
    interface = "127.0.0.1";
    port = 0;
    cors_allow_origin = "*";
    cors = Cors.default;
    max_json_body_bytes = 4096;
    security_headers = Security_headers.default;
    request_timeout_seconds = None;
    shutdown_timeout_seconds = 1.;
    log_format = Request_log.Text;
    reuse_port = false;
  }

let capture () =
  let spans = ref [] in
  ({ App_telemetry.on_span = (fun span -> spans := span :: !spans) }, spans)

let handler telemetry =
  Server.handler ~logger:false ~telemetry ~title:"Telemetry" settings
    ~shutdown:(Server_shutdown.create ()) endpoints

let attribute name span = List.assoc_opt name span.App_telemetry.attributes

let header name (reply : Http_harness.reply) =
  List.assoc_opt (String.lowercase_ascii name)
    (List.map (fun (key, value) -> (String.lowercase_ascii key, value)) reply.headers)

let test_server_span _ =
  let telemetry, spans = capture () in
  let reply = Http_harness.send (handler telemetry) "/ping?verbose=1" in
  assert_equal 200 reply.status;
  match !spans with
  | [ span ] ->
      assert_equal App_telemetry.Server span.kind;
      assert_equal "ping" span.name;
      assert_equal `Ok span.outcome;
      assert_equal (Some "ping") (attribute "operation.id" span);
      assert_equal (Some "GET") (attribute "http.request.method" span);
      assert_equal (Some "/ping") (attribute "http.route" span);
      assert_equal (Some "200") (attribute "http.response.status_code" span);
      assert_bool "the request id is on the span"
        (Option.is_some (attribute "request.id" span))
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

(* A parameterized route reports its template, not the concrete path, so the attribute
   stays low-cardinality. *)
let test_route_template _ =
  let telemetry, spans = capture () in
  assert_equal 200 (Http_harness.send (handler telemetry) "/items/42").status;
  match !spans with
  | [ span ] ->
      assert_equal "getItem" span.name;
      assert_equal (Some "/items/:id") (attribute "http.route" span);
      assert_equal None (attribute "url.path" span)
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

let test_trace_header _ =
  let telemetry, spans = capture () in
  let reply = Http_harness.send (handler telemetry) "/ping" in
  match !spans with
  | [ span ] ->
      assert_equal (Some span.trace_id) (header Request_trace.trace_header reply)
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
      assert_equal (Some "explode") (attribute "operation.id" span)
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

(* An unmatched path has no route template, so the concrete path is reported to keep the
   404 debuggable. *)
let test_router_fallback_has_no_operation _ =
  let telemetry, spans = capture () in
  assert_equal 404 (Http_harness.send (handler telemetry) "/nowhere").status;
  match !spans with
  | [ span ] ->
      assert_equal App_telemetry.Server span.kind;
      assert_equal None (attribute "operation.id" span);
      assert_equal None (attribute "http.route" span);
      assert_equal (Some "/nowhere") (attribute "url.path" span)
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

(* An incoming W3C traceparent is continued: the server span keeps the caller's trace id
   and names the caller's span as its parent. *)
let test_incoming_traceparent _ =
  let telemetry, spans = capture () in
  let trace_id = "4bf92f3577b34da6a3ce929d0e0e4736" in
  let parent_span_id = "00f067aa0ba902b7" in
  let reply =
    Http_harness.send (handler telemetry)
      ~headers:[ ("traceparent", "00-" ^ trace_id ^ "-" ^ parent_span_id ^ "-01") ]
      "/ping"
  in
  assert_equal 200 reply.status;
  match !spans with
  | [ span ] ->
      assert_equal trace_id span.trace_id;
      assert_equal (Some parent_span_id) span.parent_span_id
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

let test_cancelled_request_finishes_span _ =
  let telemetry, spans = capture () in
  let middleware = Request_telemetry.middleware ~telemetry in
  let handler = middleware (fun _request -> Lwt.fail Lwt.Canceled) in
  assert_raises Lwt.Canceled (fun () ->
      Lwt_main.run (handler (Http.request ~target:"/cancel" ())));
  match !spans with
  | [ span ] ->
      assert_equal App_telemetry.Server span.kind;
      assert_equal (`Error "canceled") span.outcome
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

let suite =
  "telemetry"
  >::: [
         "server span" >:: test_server_span;
         "route template" >:: test_route_template;
         "trace response header" >:: test_trace_header;
         "incoming traceparent" >:: test_incoming_traceparent;
         "server fault span" >:: test_server_fault_span;
         "client error is not a span error" >:: test_client_error_is_not_a_span_error;
         "router fallback has no operation" >:: test_router_fallback_has_no_operation;
         "child span links to the request" >:: test_child_span_links_to_the_request;
         "cancelled request finishes span" >:: test_cancelled_request_finishes_span;
       ]

let () = run_test_tt_main suite

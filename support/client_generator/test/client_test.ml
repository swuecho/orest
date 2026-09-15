(* Two layers of tests:

   - The runtime, driven by a scripted transport, so request construction and response
     interpretation are asserted without a socket.
   - The generated client, compiled from the fixture contract at build time and driven
     in-process against the fixture's own Dream handler. This is the end-to-end proof
     that the contract, the generator, the runtime, and the server agree. *)

open OUnit2

let run = Lwt_main.run

let member key = function
  | `Assoc fields -> List.assoc key fields
  | _ -> assert_failure (key ^ " is not an object")

let header name (request : Api_client.request) =
  request.headers
  |> List.find_opt (fun (key, _) ->
      String.equal (String.lowercase_ascii key) (String.lowercase_ascii name))
  |> Option.map snd

let scripted ?(status = 200) ?(body = "{}") () =
  let captured = ref None in
  let transport (request : Api_client.request) =
    captured := Some request;
    Lwt.return (Ok ({ status; headers = []; body } : Api_client.response))
  in
  (transport, captured)

let api_client ?(auth = fun () -> None) transport =
  Api_client.make ~auth ~transport ~base_url:"http://api.test"
    ~operations:Fixture.contracts ()

let show_error error = Format.asprintf "%a" Api_client.pp_error error

let expect_ok = function
  | Ok json -> json
  | Error error -> assert_failure (show_error error)

(* {2 Runtime} *)

let test_call_builds_request _ =
  let transport, captured = scripted ~body:{|{"ok":true}|} () in
  match
    run
      (Api_client.call_json ~operation_id:"getEntry"
         ~path:[ ("id", "42") ]
         (api_client transport))
  with
  | Ok json ->
      assert_equal (`Bool true) (member "ok" json);
      let request = Option.get !captured in
      assert_equal "GET" request.method_;
      assert_equal "http://api.test/entries/42" request.url
  | Error error -> assert_failure (show_error error)

let test_call_encodes_path_and_query _ =
  let transport, captured = scripted () in
  match
    run
      (Api_client.call ~operation_id:"search"
         ~query:[ ("tag", "a b"); ("limit", "10") ]
         (api_client transport))
  with
  | Ok _ ->
      assert_equal "http://api.test/search?tag=a%20b&limit=10"
        (Option.get !captured).url
  | Error error -> assert_failure (show_error error)

let test_call_rejects_missing_required_parameter _ =
  let transport, _ = scripted () in
  match run (Api_client.call ~operation_id:"search" (api_client transport)) with
  | Error (Api_client.Missing_parameter { name = "limit"; location = "query"; _ }) -> ()
  | Error error ->
      assert_failure ("expected a missing parameter, got " ^ show_error error)
  | Ok _ -> assert_failure "expected a missing required query parameter"

let test_call_sends_auth_header _ =
  let transport, captured = scripted () in
  match
    run
      (Api_client.call ~operation_id:"getSecret"
         (api_client ~auth:(fun () -> Some "secret") transport))
  with
  | Ok _ ->
      assert_equal (Some "Token secret") (header "Authorization" (Option.get !captured))
  | Error error -> assert_failure (show_error error)

let test_call_omits_auth_without_credential _ =
  let transport, captured = scripted () in
  match run (Api_client.call ~operation_id:"getSecret" (api_client transport)) with
  | Ok _ -> assert_equal None (header "Authorization" (Option.get !captured))
  | Error error -> assert_failure (show_error error)

let test_call_sends_json_body _ =
  let transport, captured = scripted ~status:201 () in
  match
    run
      (Api_client.call_json ~operation_id:"createEntry"
         ~body:(`Assoc [ ("name", `String "x") ])
         (api_client transport))
  with
  | Ok _ ->
      let request = Option.get !captured in
      assert_equal "POST" request.method_;
      assert_equal "http://api.test/entries" request.url;
      assert_equal (Some {|{"name":"x"}|}) request.body;
      assert_equal (Some "application/json") (header "Content-Type" request)
  | Error error -> assert_failure (show_error error)

let test_call_sends_header_parameter _ =
  let transport, captured = scripted () in
  match
    run
      (Api_client.call ~operation_id:"getTraced"
         ~headers:[ ("X-Trace-Id", "trace-1") ]
         (api_client transport))
  with
  | Ok _ -> assert_equal (Some "trace-1") (header "X-Trace-Id" (Option.get !captured))
  | Error error -> assert_failure (show_error error)

let test_call_rejects_unexpected_status _ =
  let transport, _ = scripted ~status:401 ~body:{|{"error":"unauthorized"}|} () in
  match run (Api_client.call ~operation_id:"getSecret" (api_client transport)) with
  | Error (Api_client.Unexpected_status { status = 401; _ }) -> ()
  | Error error -> assert_failure ("expected a 401, got " ^ show_error error)
  | Ok _ -> assert_failure "expected an unexpected status error"

let test_call_rejects_invalid_json _ =
  let transport, _ = scripted ~status:200 ~body:"not json" () in
  match
    run
      (Api_client.call_json ~operation_id:"getEntry"
         ~path:[ ("id", "1") ]
         (api_client transport))
  with
  | Error (Api_client.Invalid_response _) -> ()
  | Error error ->
      assert_failure ("expected an invalid response, got " ^ show_error error)
  | Ok _ -> assert_failure "expected an invalid response error"

let test_call_no_content _ =
  let transport, _ = scripted ~status:204 ~body:"" () in
  match
    run
      (Api_client.call ~operation_id:"deleteEntry"
         ~path:[ ("id", "1") ]
         (api_client transport))
  with
  | Ok None -> ()
  | Error error -> assert_failure (show_error error)
  | Ok (Some _) -> assert_failure "a 204 must not produce a body"

let test_call_unit_no_content _ =
  let transport, _ = scripted ~status:204 ~body:"" () in
  match
    run
      (Api_client.call_unit ~operation_id:"deleteEntry"
         ~path:[ ("id", "1") ]
         (api_client transport))
  with
  | Ok () -> ()
  | Error error -> assert_failure (show_error error)

let test_call_unknown_operation _ =
  let transport, _ = scripted () in
  match run (Api_client.call ~operation_id:"nope" (api_client transport)) with
  | Error (Api_client.Unknown_operation { operation_id = "nope" }) -> ()
  | Error error ->
      assert_failure ("expected an unknown operation, got " ^ show_error error)
  | Ok _ -> assert_failure "expected an unknown operation error"

let operation id : Api_contract.operation =
  {
    meth = `GET;
    path = "/a";
    tags = [];
    summary = "";
    description = None;
    operation_id = id;
    deprecated = false;
    parameters = [];
    request_body = None;
    responses = [];
    security = Api_contract.No_security;
  }

let test_make_rejects_duplicate_operation_ids _ =
  let raised =
    try
      ignore
        (Api_client.make
           ~transport:(fun _ ->
             Lwt.return
               (Ok ({ status = 200; headers = []; body = "" } : Api_client.response)))
           ~base_url:"http://api.test"
           ~operations:[ operation "a"; operation "a" ]
           ());
      false
    with Invalid_argument _ -> true
  in
  assert_bool "duplicate operation ids are rejected when the client is built" raised

(* {2 Generator output} *)

let contains haystack needle =
  let haystack_length = String.length haystack in
  let needle_length = String.length needle in
  let rec loop index =
    if index + needle_length > haystack_length then false
    else if String.equal (String.sub haystack index needle_length) needle then true
    else loop (index + 1)
  in
  loop 0

let test_generated_source _ =
  let source = Client_generator.generate Fixture.contracts in
  assert_bool "a path parameter becomes a required labelled argument"
    (contains source "let get_entry ~id ~decode ?(headers = []) client =");
  assert_bool "a JSON operation uses call_decode"
    (contains source "Api_client.call_decode");
  assert_bool "a JSON operation takes a decoder" (contains source "~decode");
  assert_bool "a no-content operation uses call_unit"
    (contains source "let delete_entry ~id ?(headers = []) client =");
  assert_bool "the operation id is carried verbatim"
    (contains source {|~operation_id:"getEntry"|});
  assert_bool "query parameters keep their required and optional shapes"
    (contains source "let search ?tag ~limit ?offset ~decode ?(headers = []) client =");
  assert_bool "a required body is a labelled argument"
    (contains source "let create_entry ~decode ?(headers = []) ~encode ~body client =");
  assert_bool "a required body encodes the domain value"
    (contains source "~body:(encode body)");
  assert_bool "a typed body operation is generated"
    (contains source "let create_note ~decode ?(headers = []) ~encode ~body client =");
  assert_bool "an optional body is optional and encoded when present"
    (contains source "let patch_note ~id ~decode ?(headers = []) ~encode ?body client ="
    && contains source "?body:(Option.map encode body)");
  assert_bool "a header parameter is a labelled argument"
    (contains source "let get_traced ~x_trace_id ~decode ?(headers = []) client =")

let test_generated_name_collision _ =
  let raised =
    try
      ignore (Client_generator.generate [ operation "getItem"; operation "get_item" ]);
      false
    with Invalid_argument _ -> true
  in
  assert_bool "two ids that produce one function name are rejected" raised

(* {2 Generated client against the fixture handler} *)

let handler = Fixture.handler ()

let generated_client ?(auth = fun () -> None) () =
  Api_client.make ~auth
    ~transport:(Api_client.dream_transport handler)
    ~base_url:"http://fixture.test" ~operations:Fixture.contracts ()

let test_generated_get_entry _ =
  match
    run
      (Generated_fixture_client.get_entry ~id:"42" ~decode:Api_client.json_decoder
         (generated_client ()))
  with
  | Ok json -> assert_equal (`String "42") (member "id" json)
  | Error error -> assert_failure (show_error error)

(* A decoder is the application's own DTO, so the same generated call returns a typed
   value instead of JSON. *)
let id_decoder = function
  | `Assoc fields -> (
      match List.assoc_opt "id" fields with
      | Some (`String id) -> Ok id
      | _ -> Error "id is missing")
  | _ -> Error "expected an object"

let test_generated_typed_decode _ =
  match
    run
      (Generated_fixture_client.get_entry ~id:"42" ~decode:id_decoder
         (generated_client ()))
  with
  | Ok id -> assert_equal "42" id
  | Error error -> assert_failure (show_error error)

let test_generated_search _ =
  match
    run
      (Generated_fixture_client.search ~tag:[ "a"; "b" ] ~limit:10
         ~decode:Api_client.json_decoder (generated_client ()))
  with
  | Ok json ->
      assert_equal (`List [ `String "a"; `String "b" ]) (member "tags" json);
      assert_equal (`Int 10) (member "limit" json);
      assert_equal `Null (member "offset" json)
  | Error error -> assert_failure (show_error error)

let test_generated_search_optional _ =
  match
    run
      (Generated_fixture_client.search ~limit:5 ~decode:Api_client.json_decoder
         (generated_client ()))
  with
  | Ok json ->
      assert_equal (`List []) (member "tags" json);
      assert_equal (`Int 5) (member "limit" json)
  | Error error -> assert_failure (show_error error)

let test_generated_create_entry _ =
  match
    run
      (Generated_fixture_client.create_entry
         ~body:(`Assoc [ ("name", `String "x") ])
         ~encode:(fun json -> json)
         ~decode:Api_client.json_decoder (generated_client ()))
  with
  | Ok json -> assert_equal (`String "x") (member "name" json)
  | Error error -> assert_failure (show_error error)

(* The same generated call takes the application's own DTO type and encoder for the
   request body, so both directions of the payload are typed. *)
let test_generated_typed_body _ =
  match
    run
      (Generated_fixture_client.create_note ~decode:Api_client.json_decoder
         ~encode:Fixture.note_to_yojson ~body:{ Fixture.text = "hello" }
         (generated_client ()))
  with
  | Ok json -> assert_equal (`String "hello") (member "text" json)
  | Error error -> assert_failure (show_error error)

(* An optional body is encoded when present and omitted otherwise; the encoder is still
   required so the payload type is fixed. *)
let test_generated_typed_optional_body _ =
  let client = generated_client () in
  (match
     run
       (Generated_fixture_client.patch_note ~id:"7" ~encode:Fixture.note_to_yojson
          ~body:{ Fixture.text = "hi" } ~decode:Api_client.json_decoder client)
   with
  | Ok json -> assert_equal (`String "hi") (member "text" json)
  | Error error -> assert_failure (show_error error));
  match
    run
      (Generated_fixture_client.patch_note ~id:"7" ~encode:Fixture.note_to_yojson
         ~decode:Api_client.json_decoder client)
  with
  | Ok json -> assert_equal `Null (member "text" json)
  | Error error -> assert_failure (show_error error)

let test_generated_delete_entry _ =
  match run (Generated_fixture_client.delete_entry ~id:"7" (generated_client ())) with
  | Ok () -> ()
  | Error error -> assert_failure (show_error error)

let test_generated_required_auth _ =
  match
    run
      (Generated_fixture_client.get_secret ~decode:Api_client.json_decoder
         (generated_client ()))
  with
  | Error (Api_client.Unexpected_status { status = 401; _ }) -> ()
  | Error error -> assert_failure ("expected a 401, got " ^ show_error error)
  | Ok _ ->
      assert_failure "a required authenticated endpoint must reject a missing token"

let test_generated_authenticated _ =
  let client = generated_client ~auth:(fun () -> Some "secret") () in
  match
    run (Generated_fixture_client.get_secret ~decode:Api_client.json_decoder client)
  with
  | Ok json -> assert_equal (`String "secret") (member "subject" json)
  | Error error -> assert_failure (show_error error)

let test_generated_required_header _ =
  match
    run
      (Generated_fixture_client.get_traced ~x_trace_id:"trace-1"
         ~decode:Api_client.json_decoder (generated_client ()))
  with
  | Ok json -> assert_equal (`String "trace-1") (member "trace" json)
  | Error error -> assert_failure (show_error error)

(* The runtime records one client span per call against the telemetry installed for the
   current fiber, so a request-level adapter sees server, database, and client spans. *)
let test_client_span _ =
  let spans = ref [] in
  let telemetry = { App_telemetry.on_span = (fun span -> spans := span :: !spans) } in
  let result =
    run
      (App_telemetry.with_telemetry telemetry (fun () ->
           Generated_fixture_client.get_entry ~id:"42" ~decode:Api_client.json_decoder
             (generated_client ())))
  in
  let _ = expect_ok result in
  match !spans with
  | [ span ] ->
      assert_equal App_telemetry.Client span.kind;
      assert_equal `Ok span.outcome;
      assert_equal (Some "getEntry") (List.assoc_opt "operation.id" span.attributes);
      assert_equal (Some "200")
        (List.assoc_opt "http.response.status_code" span.attributes)
  | spans ->
      assert_failure (Printf.sprintf "expected one span, got %d" (List.length spans))

(* The client injects a traceparent naming its own span, so a downstream service continues
   the same trace. *)
let test_client_injects_traceparent _ =
  let transport, captured = scripted () in
  let client = api_client transport in
  let parent =
    App_telemetry.start ~kind:App_telemetry.Server ~name:"parent" ~attributes:[]
  in
  let _ =
    run
      (App_telemetry.with_span parent (fun () ->
           Api_client.call ~operation_id:"getEntry" ~path:[ ("id", "1") ] client))
  in
  match !captured with
  | None -> assert_failure "the client did not send a request"
  | Some request -> (
      match header "traceparent" request with
      | None -> assert_failure "the request has no traceparent header"
      | Some value ->
          assert_bool "continues the parent trace"
            (String.starts_with ~prefix:("00-" ^ parent.trace_id ^ "-") value);
          assert_bool "is marked sampled" (String.ends_with ~suffix:"-01" value))

let suite =
  "client"
  >::: [
         "builds request" >:: test_call_builds_request;
         "encodes path and query" >:: test_call_encodes_path_and_query;
         "rejects missing required parameter"
         >:: test_call_rejects_missing_required_parameter;
         "sends auth header" >:: test_call_sends_auth_header;
         "omits auth without credential" >:: test_call_omits_auth_without_credential;
         "sends json body" >:: test_call_sends_json_body;
         "sends header parameter" >:: test_call_sends_header_parameter;
         "rejects unexpected status" >:: test_call_rejects_unexpected_status;
         "rejects invalid json" >:: test_call_rejects_invalid_json;
         "no content" >:: test_call_no_content;
         "call_unit no content" >:: test_call_unit_no_content;
         "unknown operation" >:: test_call_unknown_operation;
         "make rejects duplicate ids" >:: test_make_rejects_duplicate_operation_ids;
         "generated source" >:: test_generated_source;
         "generated name collision" >:: test_generated_name_collision;
         "generated get entry" >:: test_generated_get_entry;
         "generated typed decode" >:: test_generated_typed_decode;
         "generated search" >:: test_generated_search;
         "generated search optional" >:: test_generated_search_optional;
         "generated create entry" >:: test_generated_create_entry;
         "generated typed body" >:: test_generated_typed_body;
         "generated typed optional body" >:: test_generated_typed_optional_body;
         "generated delete entry" >:: test_generated_delete_entry;
         "generated required auth" >:: test_generated_required_auth;
         "generated authenticated" >:: test_generated_authenticated;
         "generated required header" >:: test_generated_required_header;
         "client span" >:: test_client_span;
         "client injects traceparent" >:: test_client_injects_traceparent;
       ]

let () = run_test_tt_main suite

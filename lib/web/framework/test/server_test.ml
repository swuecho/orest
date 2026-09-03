open OUnit2

(* The standard stack assembled by Server.handler, driven in-process through
   Http_harness: correlation, CORS, preflight, docs, routing, and the body limit. *)

let settings : Server.settings =
  {
    interface = "127.0.0.1";
    port = 0;
    cors_allow_origin = "http://app.test";
    max_json_body_bytes = 32;
    shutdown_timeout_seconds = 1.;
  }

let name_of_yojson = function
  | `Assoc fields -> (
      match List.assoc_opt "name" fields with
      | Some (`String value) -> Ok value
      | _ -> Error "name must be a string")
  | _ -> Error "expected an object"

let string_schema = `Assoc [ ("type", `String "string") ]

let endpoints =
  let response =
    Endpoint.json_response ~description:"Pong"
      (Api_codec.Response.make ~schema:string_schema ~encode:(fun name -> `String name))
  in
  [
    Endpoint.Json.get
      Route.(root / "ping")
      (fun _context -> Lwt_result.return "pong")
      ~auth:Authentication.public ~request:Endpoint.no_request ~summary:"Ping"
      ~operation_id:"ping" ~response;
    Endpoint.Json.post
      Route.(root / "names")
      (fun context -> Lwt_result.return (Handler_context.body context))
      ~auth:Authentication.public ~request:Endpoint.no_request ~summary:"Name"
      ~operation_id:"createName"
      ~body:
        (Api_codec.Request.identity
           ~schema:(`Assoc [ ("type", `String "object") ])
           ~decode:name_of_yojson)
      ~response;
  ]

let handler () =
  Server.handler ~logger:false ~title:"Test API" settings
    ~shutdown:(Server_shutdown.create ()) endpoints

let header name (reply : Http_harness.reply) =
  List.assoc_opt (String.lowercase_ascii name)
    (List.map (fun (key, value) -> (String.lowercase_ascii key, value)) reply.headers)

let test_routes_and_correlation _ =
  let handler = handler () in
  let reply = Http_harness.send handler "/ping" in
  assert_equal 200 reply.status;
  assert_equal (`String "pong") (Http_harness.json reply);
  assert_bool "every response carries a request id"
    (Option.is_some (header "X-Request-Id" reply));
  assert_equal (Some "http://app.test") (header "Access-Control-Allow-Origin" reply);
  assert_equal (Some "Origin") (header "Vary" reply);
  let echoed =
    Http_harness.send handler ~headers:[ ("X-Request-Id", "abc-123") ] "/ping"
  in
  assert_equal (Some "abc-123") (header "X-Request-Id" echoed);
  let missing = Http_harness.send handler "/nowhere" in
  assert_equal 404 missing.status;
  assert_bool "router misses are correlated too"
    (Option.is_some (header "X-Request-Id" missing))

let test_preflight _ =
  let reply = Http_harness.send (handler ()) ~method_:`OPTIONS "/names" in
  assert_equal 204 reply.status;
  assert_bool "preflight advertises allowed methods"
    (Option.is_some (header "Access-Control-Allow-Methods" reply))

let test_documentation_routes _ =
  let handler = handler () in
  let specification = Http_harness.send handler "/openapi.json" in
  assert_equal 200 specification.status;
  let title =
    match Http_harness.json specification with
    | `Assoc fields -> (
        match List.assoc "info" fields with
        | `Assoc info -> List.assoc "title" info
        | _ -> `Null)
    | _ -> `Null
  in
  assert_equal (`String "Test API") title;
  let docs = Http_harness.send handler "/docs" in
  assert_equal 200 docs.status;
  let contains fragment =
    match Str.search_forward (Str.regexp_string fragment) docs.body 0 with
    | _ -> true
    | exception Not_found -> false
  in
  assert_bool "the documentation page is titled after the API"
    (contains "<title>Test API</title>")

let test_configured_body_limit _ =
  let handler = handler () in
  let small =
    Http_harness.send handler ~method_:`POST ~json:{|{"name":"Al"}|} "/names"
  in
  assert_equal ~printer:string_of_int 200 small.status;
  let large =
    Http_harness.send handler ~method_:`POST
      ~json:{|{"name":"a name that is far longer than the limit"}|} "/names"
  in
  assert_equal ~printer:string_of_int 413 large.status

let test_settings_from_environment _ =
  let lookup values name = List.assoc_opt name values in
  match Env_config.load Server.settings (lookup [ ("PORT", "9090") ]) with
  | Ok settings ->
      assert_equal 9090 settings.port;
      assert_equal "0.0.0.0" settings.interface;
      assert_equal 1_048_576 settings.max_json_body_bytes
  | Error _ -> assert_failure "expected defaults to load"

let suite =
  "server"
  >::: [
         "routes and correlation" >:: test_routes_and_correlation;
         "preflight" >:: test_preflight;
         "documentation routes" >:: test_documentation_routes;
         "configured body limit" >:: test_configured_body_limit;
         "settings from environment" >:: test_settings_from_environment;
       ]

let () = run_test_tt_main suite

open OUnit2

(* The standard stack assembled by Server.handler, driven in-process through
   Http_harness: correlation, CORS, preflight, docs, routing, and the body limit. *)

let settings : Server_settings.t =
  {
    interface = "127.0.0.1";
    port = 0;
    cors_allow_origin = "http://app.test";
    cors = Cors.default;
    max_json_body_bytes = 32;
    security_headers = Security_headers.default;
    request_timeout_seconds = None;
    shutdown_timeout_seconds = 1.;
    log_format = Request_log.Text;
    reuse_port = false;
  }

let name_of_yojson = function
  | `Assoc fields -> (
      match List.assoc_opt "name" fields with
      | Some (`String value) -> Ok value
      | _ -> Error "name must be a string")
  | _ -> Error "expected an object"

let name_to_yojson name = `Assoc [ ("name", `String name) ]
let string_schema = `Assoc [ ("type", `String "string") ]

let endpoints =
  let response =
    Response.json ~description:"Pong"
      (Api_codec.Response.make ~schema:string_schema
         ~encode:(fun name -> `String name)
         ~decode:(function `String value -> Ok value | _ -> Error "expected a string"))
  in
  [
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~security:Authentication.Security.public ~summary:"Ping"
         ~operation_id:"ping" ~response
         Route.(root / "ping"))
      (fun _ -> Lwt_result.return "pong");
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~security:Authentication.Security.public ~summary:"Name"
         ~operation_id:"createName"
         ~body:
           (Api_codec.Request.make ~validate:Validation.valid
              ~schema:(`Assoc [ ("type", `String "object") ])
              ~decode:name_of_yojson ~encode:name_to_yojson)
         ~response
         Route.(root / "names"))
      (fun _ body -> Lwt_result.return body);
  ]

let handler () =
  Server.handler ~logger:false ~title:"Test API" settings
    ~shutdown:(Server_shutdown.create ()) endpoints

let header name (reply : Http_harness.reply) =
  List.assoc_opt (String.lowercase_ascii name)
    (List.map (fun (key, value) -> (String.lowercase_ascii key, value)) reply.headers)

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

let has_vary value (reply : Http_harness.reply) =
  List.exists
    (fun (name, v) ->
      String.equal (String.lowercase_ascii name) "vary" && String.equal v value)
    reply.headers

let test_routes_and_correlation _ =
  let handler = handler () in
  let reply =
    Http_harness.send handler ~headers:[ ("Origin", "http://app.test") ] "/ping"
  in
  assert_equal 200 reply.status;
  assert_equal (`String "pong") (Http_harness.json reply);
  assert_bool "every response carries a request id"
    (Option.is_some (header "X-Request-Id" reply));
  assert_equal (Some "http://app.test") (header "Access-Control-Allow-Origin" reply);
  (* CORS and compression each add a [Vary] line; together they list both. *)
  assert_bool "Vary names Origin" (has_vary "Origin" reply);
  let echoed =
    Http_harness.send handler ~headers:[ ("X-Request-Id", "abc-123") ] "/ping"
  in
  assert_equal (Some "abc-123") (header "X-Request-Id" echoed);
  let missing = Http_harness.send handler "/nowhere" in
  assert_equal 404 missing.status;
  assert_bool "router misses are correlated too"
    (Option.is_some (header "X-Request-Id" missing))

let test_preflight _ =
  let reply =
    Http_harness.send (handler ()) ~method_:`OPTIONS
      ~headers:[ ("Origin", "http://app.test") ]
      "/names"
  in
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

(* An endpoint can override the server's configured limit; [max_body_bytes = 16]
   accepts the 12-byte body and rejects the 23-byte one even though the server allows
   32. *)
let test_per_endpoint_body_limit _ =
  let response =
    Response.json ~description:"Ok"
      (Api_codec.Response.make ~schema:string_schema
         ~encode:(fun name -> `String name)
         ~decode:(function `String value -> Ok value | _ -> Error "expected a string"))
  in
  let strict =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~security:Authentication.Security.public ~summary:"Strict"
         ~operation_id:"strictName" ~max_body_bytes:16
         ~body:
           (Api_codec.Request.make ~validate:Validation.valid
              ~schema:(`Assoc [ ("type", `String "object") ])
              ~decode:name_of_yojson ~encode:name_to_yojson)
         ~response
         Route.(root / "strict"))
      (fun _ body -> Lwt_result.return body)
  in
  let handler =
    Server.handler ~logger:false ~title:"Test API" settings
      ~shutdown:(Server_shutdown.create ()) (endpoints @ [ strict ])
  in
  let small =
    Http_harness.send handler ~method_:`POST ~json:{|{"name":"A"}|} "/strict"
  in
  assert_equal ~printer:string_of_int 200 small.status;
  let large =
    Http_harness.send handler ~method_:`POST ~json:{|{"name":"a long name"}|} "/strict"
  in
  assert_equal ~printer:string_of_int 413 large.status

let test_settings_from_environment _ =
  let lookup values name = List.assoc_opt name values in
  match Env_config.load Orest_web_env.settings (lookup [ ("PORT", "9090") ]) with
  | Ok settings ->
      assert_equal 9090 settings.port;
      assert_equal "0.0.0.0" settings.interface;
      assert_equal 1_048_576 settings.max_json_body_bytes
  | Error _ -> assert_failure "expected defaults to load"

let test_openapi_version_and_servers _ =
  let handler =
    Server.handler ~logger:false ~title:"Test API" ~version:"2.3.4"
      ~servers:[ "https://api.test" ] settings ~shutdown:(Server_shutdown.create ())
      endpoints
  in
  let specification = Http_harness.json (Http_harness.send handler "/openapi.json") in
  assert_equal (`String "2.3.4") (assoc "version" (assoc "info" specification));
  assert_equal
    (`List [ `Assoc [ ("url", `String "https://api.test") ] ])
    (assoc "servers" specification)

let test_unknown_route_is_json_404 _ =
  let reply = Http_harness.send (handler ()) "/nowhere" in
  assert_equal 404 reply.status;
  assert_equal
    (`Assoc [ ("error", `String "route"); ("code", `String "not_found") ])
    (Http_harness.json reply)

let test_wrong_method_is_405 _ =
  let reply = Http_harness.send (handler ()) ~method_:`POST "/ping" in
  assert_equal 405 reply.status;
  assert_equal (Some "GET, HEAD") (header "Allow" reply);
  assert_equal
    (`Assoc
       [
         ("error", `String "method not allowed; allowed: GET, HEAD");
         ("code", `String "method_not_allowed");
       ])
    (Http_harness.json reply)

let test_cors_exposes_correlation _ =
  let no_origin = Http_harness.send (handler ()) "/ping" in
  assert_equal None (header "Access-Control-Allow-Origin" no_origin);
  assert_bool "Vary names Origin even without Origin header"
    (has_vary "Origin" no_origin);
  let reflected =
    Http_harness.send (handler ()) ~headers:[ ("Origin", "http://app.test") ] "/ping"
  in
  assert_equal (Some "http://app.test") (header "Access-Control-Allow-Origin" reflected);
  assert_equal (Some "Idempotent-Replayed, X-Request-Id, X-Trace-Id")
    (header "Access-Control-Expose-Headers" reflected);
  assert_equal
    (Some "Accept, Authorization, Content-Type, Idempotency-Key, X-Request-Id")
    (header "Access-Control-Allow-Headers" reflected);
  assert_equal (Some "true") (header "Access-Control-Allow-Credentials" reflected);
  let preflight =
    Http_harness.send (handler ()) ~method_:`OPTIONS
      ~headers:[ ("Origin", "http://app.test") ]
      "/names"
  in
  assert_equal (Some "86400") (header "Access-Control-Max-Age" preflight)

let test_cors_reflects_allowed_origin _ =
  let settings = { settings with cors_allow_origin = "http://a.test, http://b.test" } in
  let handler =
    Server.handler ~logger:false ~title:"Test API" settings
      ~shutdown:(Server_shutdown.create ()) endpoints
  in
  let reply =
    Http_harness.send handler ~headers:[ ("Origin", "http://b.test") ] "/ping"
  in
  assert_equal (Some "http://b.test") (header "Access-Control-Allow-Origin" reply);
  let rejected =
    Http_harness.send handler ~headers:[ ("Origin", "http://evil.test") ] "/ping"
  in
  assert_equal None (header "Access-Control-Allow-Origin" rejected);
  assert_equal None (header "Access-Control-Allow-Credentials" rejected);
  assert_bool "Vary names Origin on rejected origin" (has_vary "Origin" rejected)

let test_cors_is_configurable _ =
  let cors =
    {
      Cors.default with
      allow_headers = [ "Accept"; "Content-Type"; "Idempotency-Key" ];
      expose_headers = [ "X-Request-Id"; "X-Total-Count" ];
      max_age_seconds = 600;
      allow_credentials = false;
    }
  in
  let handler =
    Server.handler ~logger:false ~title:"Test API" { settings with cors }
      ~shutdown:(Server_shutdown.create ()) endpoints
  in
  let reply =
    Http_harness.send handler ~headers:[ ("Origin", "http://app.test") ] "/ping"
  in
  assert_equal (Some "Accept, Content-Type, Idempotency-Key")
    (header "Access-Control-Allow-Headers" reply);
  assert_equal (Some "X-Request-Id, X-Total-Count")
    (header "Access-Control-Expose-Headers" reply);
  assert_equal None (header "Access-Control-Allow-Credentials" reply);
  let preflight =
    Http_harness.send handler ~method_:`OPTIONS
      ~headers:[ ("Origin", "http://app.test") ]
      "/names"
  in
  assert_equal (Some "600") (header "Access-Control-Max-Age" preflight)

let test_application_middleware_wraps_the_router _ =
  let seen = ref [] in
  let marker _inner request =
    seen := Http.meth request :: !seen;
    Lwt.return
      (Http.bytes ~status:`Accepted ~content_type:"text/plain" "short-circuited")
  in
  let handler =
    Server.handler ~logger:false ~middleware:[ marker ] ~title:"Test API" settings
      ~shutdown:(Server_shutdown.create ()) endpoints
  in
  let reply = Http_harness.send handler "/ping" in
  assert_equal 202 reply.status;
  assert_equal "short-circuited" reply.body;
  assert_equal [ `GET ] !seen;
  assert_bool "middleware runs inside correlation"
    (Option.is_some (header "X-Request-Id" reply))

let test_middleware_exceptions_use_the_error_responder _ =
  let boom _inner _request = failwith "middleware boom" in
  let handler =
    Server.handler ~logger:false ~middleware:[ boom ] ~title:"Test API" settings
      ~shutdown:(Server_shutdown.create ()) endpoints
  in
  let reply = Http_harness.send handler "/ping" in
  assert_equal 500 reply.status;
  assert_equal
    (`Assoc
       [
         ("error", `String "internal server error"); ("code", `String "internal_error");
       ])
    (Http_harness.json reply)

let test_head_reuses_get_without_body _ =
  let handler = handler () in
  let get = Http_harness.send handler "/ping" in
  let head = Http_harness.send handler ~method_:`HEAD "/ping" in
  assert_equal get.status head.status;
  assert_equal "" head.body;
  assert_bool "HEAD carries the correlation header"
    (Option.is_some (header "X-Request-Id" head));
  let missing = Http_harness.send handler ~method_:`HEAD "/nowhere" in
  assert_equal 404 missing.status;
  assert_equal "" missing.body;
  let wrong = Http_harness.send handler ~method_:`HEAD "/names" in
  assert_equal 405 wrong.status;
  assert_equal (Some "POST") (header "Allow" wrong);
  assert_equal "" wrong.body;
  let docs = Http_harness.send handler ~method_:`HEAD "/openapi.json" in
  assert_equal 200 docs.status;
  assert_equal "" docs.body

let test_top_level_exception_boundary _ =
  let handler =
    Router.guard (Error_policy.make ()) ~component:"server" ~operation:"middleware"
      (fun _request -> failwith "boom")
  in
  let reply = Http_harness.send handler "/anything" in
  assert_equal 500 reply.status;
  assert_equal
    (`Assoc
       [
         ("error", `String "internal server error"); ("code", `String "internal_error");
       ])
    (Http_harness.json reply)

(* The endpoint policy renders the server's fallbacks, so a 404 or 405 shares the error
   body of the endpoints. *)
let test_policy_renders_fallbacks _ =
  let policy =
    Error_policy.make
      ~error_body:(fun error ->
        `Assoc [ ("policy", `String (Error_policy.error_message error)) ])
      ()
  in
  let handler =
    Server.handler ~logger:false ~policy ~title:"Test API" settings
      ~shutdown:(Server_shutdown.create ()) endpoints
  in
  let missing = Http_harness.send handler "/nowhere" in
  assert_equal 404 missing.status;
  assert_equal (`Assoc [ ("policy", `String "route") ]) (Http_harness.json missing);
  let wrong = Http_harness.send handler ~method_:`POST "/ping" in
  assert_equal 405 wrong.status;
  assert_equal (Some "GET, HEAD") (header "Allow" wrong);
  assert_equal
    (`Assoc [ ("policy", `String "method not allowed; allowed: GET, HEAD") ])
    (Http_harness.json wrong)

let test_extra_routes_are_mounted _ =
  let extra =
    Router.get "/extra" (fun _request ->
        Lwt.return (Http.bytes ~status:`OK ~content_type:"text/plain" "extra"))
  in
  let handler =
    Server.handler ~logger:false ~title:"Test API" ~routes:[ extra ] settings
      ~shutdown:(Server_shutdown.create ()) endpoints
  in
  let reply = Http_harness.send handler "/extra" in
  assert_equal 200 reply.status;
  assert_equal "extra" reply.body;
  let typed = Http_harness.send handler "/ping" in
  assert_equal 200 typed.status;
  assert_equal (`String "pong") (Http_harness.json typed);
  assert_equal 404 (Http_harness.send handler "/nowhere").status

let test_documentation_can_be_disabled _ =
  let handler =
    Server.handler ~logger:false ~title:"Test API" ~docs:false settings
      ~shutdown:(Server_shutdown.create ()) endpoints
  in
  assert_equal 404 (Http_harness.send handler "/openapi.json").status;
  assert_equal 404 (Http_harness.send handler "/docs").status;
  assert_equal 200 (Http_harness.send handler "/ping").status

let test_request_timeout _ =
  let response =
    Response.json ~description:"Slow"
      (Api_codec.Response.make ~schema:string_schema ~encode:Fun.id ~decode:Result.ok)
  in
  let slow =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~security:Authentication.Security.public ~summary:"Slow"
         ~operation_id:"slow" ~response
         Route.(root / "slow"))
      (fun _ ->
        let open Lwt.Syntax in
        let+ () = Lwt_unix.sleep 10.0 in
        (Ok (`String "late") : (Yojson.Safe.t, App_error.t) result))
  in
  let handler =
    Server.handler ~logger:false ~title:"Test API"
      { settings with request_timeout_seconds = Some 0.05 }
      ~shutdown:(Server_shutdown.create ()) [ slow ]
  in
  let reply = Http_harness.send handler "/slow" in
  assert_equal 503 reply.status;
  assert_bool "a timeout response is still correlated"
    (Option.is_some (header "X-Request-Id" reply))

let test_security_headers _ =
  let reply = Http_harness.send (handler ()) "/ping" in
  assert_equal (Some "nosniff") (header "X-Content-Type-Options" reply);
  assert_equal (Some "DENY") (header "X-Frame-Options" reply);
  assert_equal (Some "strict-origin-when-cross-origin") (header "Referrer-Policy" reply);
  assert_equal (Some "frame-ancestors 'none'") (header "Content-Security-Policy" reply);
  assert_bool "HSTS is present"
    (Option.is_some (header "Strict-Transport-Security" reply))

let test_security_headers_can_be_disabled _ =
  let disabled = { settings with security_headers = Security_headers.none } in
  let handler =
    Server.handler ~logger:false ~title:"Test API" disabled
      ~shutdown:(Server_shutdown.create ()) endpoints
  in
  assert_equal None
    (header "X-Content-Type-Options" (Http_harness.send handler "/ping"))

let suite =
  "server"
  >::: [
         "routes and correlation" >:: test_routes_and_correlation;
         "preflight" >:: test_preflight;
         "documentation routes" >:: test_documentation_routes;
         "configured body limit" >:: test_configured_body_limit;
         "per-endpoint body limit" >:: test_per_endpoint_body_limit;
         "settings from environment" >:: test_settings_from_environment;
         "OpenAPI version and servers" >:: test_openapi_version_and_servers;
         "unknown route is JSON 404" >:: test_unknown_route_is_json_404;
         "wrong method is 405" >:: test_wrong_method_is_405;
         "CORS exposes correlation" >:: test_cors_exposes_correlation;
         "CORS reflects allowed origin" >:: test_cors_reflects_allowed_origin;
         "CORS is configurable" >:: test_cors_is_configurable;
         "application middleware wraps the router"
         >:: test_application_middleware_wraps_the_router;
         "middleware exceptions use the error responder"
         >:: test_middleware_exceptions_use_the_error_responder;
         "HEAD reuses GET without a body" >:: test_head_reuses_get_without_body;
         "policy renders fallbacks" >:: test_policy_renders_fallbacks;
         "extra routes are mounted" >:: test_extra_routes_are_mounted;
         "documentation can be disabled" >:: test_documentation_can_be_disabled;
         "request timeout" >:: test_request_timeout;
         "security headers" >:: test_security_headers;
         "security headers can be disabled" >:: test_security_headers_can_be_disabled;
         "top-level exception boundary" >:: test_top_level_exception_boundary;
       ]

let () = run_test_tt_main suite

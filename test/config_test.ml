open OUnit2
open Orest_config

let lookup values name = List.assoc_opt name values

let test_defaults _context =
  match Config.load_from (lookup []) with
  | Error _ -> assert_failure "expected valid defaults"
  | Ok config ->
      assert_equal 8080 config.server.port;
      assert_equal "http://localhost:8080"
        (Config.Public_url.to_string config.public_api_url);
      assert_equal 604_800 config.jwt_lifetime_seconds;
      assert_equal 1_048_576 config.server.max_json_body_bytes;
      assert_equal 30. config.server.shutdown_timeout_seconds;
      assert_equal None config.database_statement_timeout_ms

let test_statement_timeout _context =
  let load values = Config.load_from (lookup values) in
  (match load [ ("DATABASE_STATEMENT_TIMEOUT_MS", "5000") ] with
  | Ok config -> assert_equal (Some 5_000) config.database_statement_timeout_ms
  | Error _ -> assert_failure "expected 5000 to parse");
  (match load [ ("DATABASE_STATEMENT_TIMEOUT_MS", "0") ] with
  | Ok config -> assert_equal None config.database_statement_timeout_ms
  | Error _ -> assert_failure "expected 0 to disable the timeout");
  match load [ ("DATABASE_STATEMENT_TIMEOUT_MS", "-1") ] with
  | Ok _ -> assert_failure "expected a negative timeout to be rejected"
  | Error errors ->
      assert_equal
        [ "DATABASE_STATEMENT_TIMEOUT_MS" ]
        (List.map (fun (error : Config.error) -> error.variable) errors)

let test_trusted_proxies _context =
  let load values = Config.load_from (lookup values) in
  (match load [] with
  | Ok config -> assert_equal [] config.trusted_proxies
  | Error _ -> assert_failure "expected no trusted proxies by default");
  (match load [ ("TRUSTED_PROXIES", "127.0.0.1, ::1") ] with
  | Ok config ->
      assert_equal
        (List.map Unix.inet_addr_of_string [ "127.0.0.1"; "::1" ])
        config.trusted_proxies
  | Error _ -> assert_failure "expected IPv4 and IPv6 addresses to parse");
  match load [ ("TRUSTED_PROXIES", "127.0.0.1,proxy.internal") ] with
  | Ok _ -> assert_failure "expected a host name to be rejected"
  | Error errors ->
      assert_equal [ "TRUSTED_PROXIES" ]
        (List.map (fun (error : Config.error) -> error.variable) errors)

let test_accumulates_errors _context =
  let values =
    [
      ("DATABASE_URL", "http://example.com");
      ("PORT", "70000");
      ("JWT_SECRET", "short");
      ("JWT_LIFETIME_SECONDS", "0");
      ("MAX_JSON_BODY_BYTES", "lots");
      ("SHUTDOWN_TIMEOUT_SECONDS", "-1");
    ]
  in
  match Config.load_from (lookup values) with
  | Ok _ -> assert_failure "expected invalid configuration"
  | Error errors ->
      assert_equal
        [
          "DATABASE_URL";
          "JWT_SECRET";
          "JWT_LIFETIME_SECONDS";
          "PORT";
          "MAX_JSON_BODY_BYTES";
          "SHUTDOWN_TIMEOUT_SECONDS";
        ]
        (List.map (fun (error : Config.error) -> error.variable) errors)

let () =
  run_test_tt_main
    ("config"
    >::: [
           "defaults" >:: test_defaults;
           "statement timeout" >:: test_statement_timeout;
           "trusted proxies" >:: test_trusted_proxies;
           "accumulates errors" >:: test_accumulates_errors;
         ])

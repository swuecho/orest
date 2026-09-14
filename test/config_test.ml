open OUnit2
open Todo_backend_config

let lookup values name = List.assoc_opt name values

let test_defaults _context =
  match Config.load_from (lookup []) with
  | Error _ -> assert_failure "expected valid defaults"
  | Ok config ->
      assert_equal 8080 config.server.port;
      assert_equal "http://localhost:8080"
        (Config.Public_url.to_string config.public_api_url);
      assert_equal "http://localhost:8080/todos"
        (Config.Public_url.to_string config.public_todos_url);
      assert_equal 604_800 config.jwt_lifetime_seconds;
      assert_equal 1_048_576 config.server.max_json_body_bytes;
      assert_equal 30. config.server.shutdown_timeout_seconds

let test_accumulates_errors _context =
  let values =
    [
      ("DATABASE_URL", "http://example.com");
      ("PUBLIC_TODOS_URL", "relative");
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
          "PUBLIC_TODOS_URL";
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
           "accumulates errors" >:: test_accumulates_errors;
         ])

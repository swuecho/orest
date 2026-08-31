open OUnit2
open Todo_backend_config

let lookup values name = List.assoc_opt name values

let test_defaults _context =
  match Config.load_from (lookup []) with
  | Error _ -> assert_failure "expected valid defaults"
  | Ok config ->
      assert_equal 8080 (Config.Port.to_int config.port);
      assert_equal "http://localhost:8080/todos"
        (Config.Public_url.to_string config.public_todos_url)

let test_accumulates_errors _context =
  let values =
    [
      ("DATABASE_URL", "http://example.com");
      ("PUBLIC_TODOS_URL", "relative");
      ("PORT", "70000");
      ("JWT_SECRET", "short");
    ]
  in
  match Config.load_from (lookup values) with
  | Ok _ -> assert_failure "expected invalid configuration"
  | Error errors ->
      assert_equal
        [ "DATABASE_URL"; "PUBLIC_TODOS_URL"; "PORT"; "JWT_SECRET" ]
        (List.map (fun (error : Config.error) -> error.variable) errors)

let () =
  run_test_tt_main
    ("config"
    >::: [
           "defaults" >:: test_defaults;
           "accumulates errors" >:: test_accumulates_errors;
         ])

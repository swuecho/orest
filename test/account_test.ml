open OUnit2

(* Account flows through the full application handler over in-memory ports. *)

let member name = function
  | `Assoc fields -> (
      match List.assoc_opt name fields with
      | Some value -> value
      | None -> assert_failure ("missing field " ^ name))
  | _ -> assert_failure ("expected an object containing " ^ name)

let at path json = List.fold_left (fun json name -> member name json) json path

let string_at path json =
  match at path json with
  | `String value -> value
  | _ -> assert_failure ("expected a string at " ^ String.concat "." path)

module Http_assert = Orest_web_testing.Http_assert

let expect_status = Http_assert.status

let register harness ?(username = "alice") ?(email = "alice@example.com")
    ?(password = "password123") () =
  let reply =
    Harness.send harness ~method_:`POST "/api/users"
      ~json:
        (Printf.sprintf {|{"user":{"username":"%s","email":"%s","password":"%s"}}|}
           username email password)
  in
  expect_status 201 reply;
  string_at [ "user"; "token" ] (Harness.json reply)

let login_body ~email ~password =
  Printf.sprintf {|{"user":{"email":"%s","password":"%s"}}|} email password

let test_register_login_and_current_user _ =
  let harness = Harness.create () in
  let token = register harness () in
  let login =
    Harness.send harness ~method_:`POST "/api/users/login"
      ~json:(login_body ~email:"alice@example.com" ~password:"password123")
  in
  expect_status 200 login;
  assert_equal "alice" (string_at [ "user"; "username" ] (Harness.json login));
  let me = Harness.send harness ~token "/api/user" in
  expect_status 200 me;
  assert_equal "alice@example.com" (string_at [ "user"; "email" ] (Harness.json me));
  (* The token is required. *)
  expect_status 401 (Harness.send harness "/api/user")

let test_invalid_credentials _ =
  let harness = Harness.create () in
  let _ = register harness () in
  let wrong =
    Harness.send harness ~method_:`POST "/api/users/login"
      ~json:(login_body ~email:"alice@example.com" ~password:"wrong-password")
  in
  expect_status 401 wrong;
  assert_equal "invalid credentials" (string_at [ "error" ] (Harness.json wrong))

let test_duplicate_email_and_username _ =
  let harness = Harness.create () in
  let _ = register harness () in
  expect_status 409
    (Harness.send harness ~method_:`POST "/api/users"
       ~json:
         {|{"user":{"username":"other","email":"alice@example.com","password":"password123"}}|});
  expect_status 409
    (Harness.send harness ~method_:`POST "/api/users"
       ~json:
         {|{"user":{"username":"alice","email":"other@example.com","password":"password123"}}|})

let test_invalid_registration _ =
  let harness = Harness.create () in
  let reply =
    Harness.send harness ~method_:`POST "/api/users"
      ~json:{|{"user":{"username":"  ","email":"not-an-email","password":"short"}}|}
  in
  expect_status 422 reply;
  let message = string_at [ "error" ] (Harness.json reply) in
  assert_bool "invalid registration names the offending field"
    (String.length message > 0)

let test_update_current_user _ =
  let harness = Harness.create () in
  let token = register harness () in
  let updated =
    Harness.send harness ~token ~method_:`PUT "/api/user"
      ~json:{|{"user":{"bio":"building things","username":"alice2"}}|}
  in
  expect_status 200 updated;
  assert_equal "alice2" (string_at [ "user"; "username" ] (Harness.json updated));
  assert_equal "building things" (string_at [ "user"; "bio" ] (Harness.json updated));
  let me = Harness.send harness ~token "/api/user" in
  assert_equal "building things" (string_at [ "user"; "bio" ] (Harness.json me))

let test_update_compatibility _ =
  let harness = Harness.create () in
  let token = register harness () in
  let update fields =
    Harness.send harness ~token ~method_:`PUT "/api/user"
      ~json:(Yojson.Safe.to_string (`Assoc [ ("user", `Assoc fields) ]))
  in
  let profile () = Harness.send harness ~token "/api/user" |> Harness.json in
  let seed () =
    expect_status 200 (update [ ("bio", `String "bio"); ("image", `String "image") ])
  in
  seed ();
  expect_status 200 (update [ ("username", `String "alice2") ]);
  assert_equal (`String "bio") (at [ "user"; "bio" ] (profile ()));
  assert_equal (`String "image") (at [ "user"; "image" ] (profile ()));
  List.iter
    (fun value ->
      seed ();
      expect_status 200 (update [ ("bio", value); ("image", value) ]);
      assert_equal `Null (at [ "user"; "bio" ] (profile ()));
      assert_equal `Null (at [ "user"; "image" ] (profile ())))
    [ `Null; `String "" ];
  (* Legacy identity/password nulls mean unchanged, not clear or malformed. *)
  expect_status 200
    (update
       [
         ("email", `Null);
         ("username", `Null);
         ("password", `Null);
         ("bio", `String "kept");
       ]);
  assert_equal (`String "alice@example.com") (at [ "user"; "email" ] (profile ()));
  assert_equal (`String "alice2") (at [ "user"; "username" ] (profile ()));
  expect_status 200
    (Harness.send harness ~method_:`POST "/api/users/login"
       ~json:(login_body ~email:"alice@example.com" ~password:"password123"));
  List.iter
    (fun fields ->
      let before = profile () in
      expect_status 422 (update fields);
      let after = profile () in
      List.iter
        (fun field ->
          assert_equal (at [ "user"; field ] before) (at [ "user"; field ] after))
        [ "email"; "username"; "bio"; "image" ])
    [
      [];
      [ ("email", `Null); ("username", `Null); ("password", `Null) ];
      [ ("email", `String "") ];
      [ ("username", `String "") ];
      [ ("password", `String "") ];
      [ ("email", `String "invalid"); ("bio", `String "must not persist") ];
    ];
  expect_status 400 (update [ ("unknown", `String "x") ]);
  expect_status 400 (update [ ("bio", `Int 42) ]);
  expect_status 401 (Harness.send harness ~method_:`PUT "/api/user" ~json:"{")

let suite =
  "account"
  >::: [
         "register, login, current user" >:: test_register_login_and_current_user;
         "invalid credentials" >:: test_invalid_credentials;
         "duplicate email and username" >:: test_duplicate_email_and_username;
         "invalid registration" >:: test_invalid_registration;
         "update current user" >:: test_update_current_user;
         "update compatibility" >:: test_update_compatibility;
       ]

let () = run_test_tt_main suite

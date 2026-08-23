open OUnit2

let test_password_hashing _ =
  let password_hash = Security.hash_password "correct horse battery staple" in
  assert_bool "the correct password should verify"
    (Security.verify_password ~password:"correct horse battery staple" password_hash);
  assert_bool "an incorrect password should not verify"
    (not (Security.verify_password ~password:"wrong" password_hash))

let test_tokens _ =
  let token = Security.issue_token ~secret:"test-secret" 42L in
  assert_equal (Some 42L) (Security.verify_token ~secret:"test-secret" token);
  assert_equal None (Security.verify_token ~secret:"wrong-secret" token)

let test_slugify _ =
  assert_equal "hello-realworld" (Security.slugify "Hello, RealWorld!")

let suite =
  "security"
  >::: [ "password hashing" >:: test_password_hashing;
         "tokens" >:: test_tokens;
         "slugify" >:: test_slugify
       ]

let () = run_test_tt_main suite

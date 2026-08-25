open OUnit2

let test_password_hashing _ =
  let password_hash = Password_hasher.hash "correct horse battery staple" in
  assert_bool "the password hash should use Argon2id"
    (String.starts_with ~prefix:"$argon2id$" password_hash);
  assert_bool "the correct password should verify"
    (Password_hasher.verify ~password:"correct horse battery staple" password_hash);
  assert_bool "an incorrect password should not verify"
    (not (Password_hasher.verify ~password:"wrong" password_hash))

let test_malformed_password_hash _ =
  assert_bool "a malformed hash should not verify"
    (not (Password_hasher.verify ~password:"password" "not-a-password-hash"))

let test_existing_argon2_hash _ =
  let encoded =
    "$argon2id$v=19$m=65536,t=3,p=1$MTIzNDU2Nzg5MDEyMzQ1Ng$Pmx2uXhRcmqdfaFLttAwRYRHMi0tMW41NxANH6npXPY"
  in
  assert_bool "an existing standard Argon2id hash should verify"
    (Password_hasher.verify ~password:"password" encoded)

let test_tokens _ =
  let issued_at = 1_000. in
  let token = Auth_token.issue ~now:issued_at ~secret:"test-secret" 42L in
  assert_equal (Some 42L) (Auth_token.verify ~now:issued_at ~secret:"test-secret" token);
  assert_equal None (Auth_token.verify ~now:issued_at ~secret:"wrong-secret" token);
  assert_equal None
    (Auth_token.verify
       ~now:(issued_at +. (8. *. 24. *. 60. *. 60.))
       ~secret:"test-secret" token)

let suite =
  "security"
  >::: [
         "password hashing" >:: test_password_hashing;
         "malformed password hash" >:: test_malformed_password_hash;
         "existing Argon2 hash" >:: test_existing_argon2_hash;
         "tokens" >:: test_tokens;
       ]

let () = run_test_tt_main suite

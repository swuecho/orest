open OUnit2

let password value = Password.parse value |> Result.get_ok

let test_password_hashing _ =
  let new_password =
    New_password.parse "correct horse battery staple" |> Result.get_ok
  in
  let password_hash = Argon2_password_hasher.service.hash new_password in
  assert_bool "the password hash should use Argon2id"
    (Password_hash.to_string password_hash |> String.starts_with ~prefix:"$argon2id$");
  assert_bool "the correct password should verify"
    (Argon2_password_hasher.service.verify
       ~password:(password "correct horse battery staple")
       password_hash);
  assert_bool "an incorrect password should not verify"
    (not
       (Argon2_password_hasher.service.verify ~password:(password "wrong") password_hash))

let test_malformed_password_hash _ =
  assert_bool "a malformed hash should not verify"
    (not
       (Argon2_password_hasher.service.verify ~password:(password "password")
          (Password_hash.of_string "not-a-password-hash")))

let test_existing_argon2_hash _ =
  let encoded =
    "$argon2id$v=19$m=65536,t=3,p=1$MTIzNDU2Nzg5MDEyMzQ1Ng$Pmx2uXhRcmqdfaFLttAwRYRHMi0tMW41NxANH6npXPY"
  in
  assert_bool "an existing standard Argon2id hash should verify"
    (Argon2_password_hasher.service.verify ~password:(password "password")
       (Password_hash.of_string encoded))

let test_tokens _ =
  let issued_at = 1_000. in
  let lifetime = 60. in
  let service ~now ~secret = Jwt_token_service.create ~now ~secret ~lifetime in
  let tokens = service ~now:(fun () -> issued_at) ~secret:"test-secret" in
  let token = tokens.issue (User_id.of_int64 42L) in
  assert_equal (Some (User_id.of_int64 42L)) (tokens.verify token);
  let wrong = service ~now:(fun () -> issued_at) ~secret:"wrong-secret" in
  assert_equal None (wrong.verify token);
  let still_valid =
    service ~now:(fun () -> issued_at +. lifetime -. 1.) ~secret:"test-secret"
  in
  assert_equal (Some (User_id.of_int64 42L)) (still_valid.verify token);
  let expired = service ~now:(fun () -> issued_at +. lifetime) ~secret:"test-secret" in
  assert_equal None (expired.verify token)

let suite =
  "security"
  >::: [
         "password hashing" >:: test_password_hashing;
         "malformed password hash" >:: test_malformed_password_hash;
         "existing Argon2 hash" >:: test_existing_argon2_hash;
         "tokens" >:: test_tokens;
       ]

let () = run_test_tt_main suite

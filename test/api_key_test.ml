open OUnit2

(* Machine-credential flows through the full application handler over PostgreSQL, called
   through the typed client: each call is the operation's spec, so its arguments, body,
   and decoded answer have the types the server's handler has, and every exchange is
   checked against the contract. *)

let run = Lwt_main.run

let ok = function
  | Ok value -> value
  | Error error ->
      assert_failure
        (Format.asprintf "unexpected %a" Orest_web_client.Client.pp_error error)

let expect_status expected = function
  | Error (Orest_web_client.Client.Status { status; _ }) when status = expected -> ()
  | Ok _ -> assert_failure (Printf.sprintf "expected %d, got a success" expected)
  | Error error ->
      assert_failure
        (Format.asprintf "expected %d, got %a" expected Orest_web_client.Client.pp_error
           error)

let call = Orest_web_client.Client.call

let contains haystack needle =
  let length = String.length needle in
  let rec at index =
    index + length <= String.length haystack
    && (String.equal (String.sub haystack index length) needle || at (index + 1))
  in
  at 0

let register harness ~username ~email =
  let user =
    run
      (call (Harness.client harness)
         (Account_api.register_user ())
         { Account_dto.user = { username; email; password = "password123" } })
    |> ok
  in
  user.token

let create_key ?(name = "ci") ?expires_at harness ~token =
  run
    (call
       (Harness.client ~token harness)
       (Api_key_api.create_api_key ())
       { Api_key_dto.name; expires_at })
  |> ok

let current_user harness ~token =
  run (call (Harness.client ~token harness) (Account_api.get_current_user ()) ())

let list_keys harness ~token =
  run (call (Harness.client ~token harness) (Api_key_api.list_api_keys ()) ())

let revoke harness ~token id =
  run
    (call
       (Harness.client ~token harness)
       (Api_key_api.revoke_api_key ())
       (Api_key_id.of_int64 id) ())

let test_create_authenticates_and_lists _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let created = create_key harness ~token in
  assert_bool "secret is prefixed" (String.starts_with ~prefix:"osk_" created.secret);
  (* The key works as a bearer credential on an ordinary endpoint. *)
  let me = current_user harness ~token:created.secret |> ok in
  assert_equal "alice@example.com" me.email;
  (* Listing returns metadata only. *)
  let keys = list_keys harness ~token |> ok in
  assert_equal 1 (List.length keys);
  assert_equal created.api_key.id (List.hd keys).id;
  (* The wire form itself must never carry the secret, so this one check reads the
     listing raw rather than through its codec, which would drop an extra field. *)
  let listed = (Harness.send harness ~token "/api/api-keys").body in
  assert_bool "the list response never carries the secret"
    (not (contains listed created.secret))

let test_secret_shown_once_and_prefix _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let created = create_key harness ~token in
  let key = List.hd (list_keys harness ~token |> ok) in
  assert_bool "prefix identifies the key"
    (String.starts_with ~prefix:key.prefix created.secret
    && String.length key.prefix < String.length created.secret)

let test_revoke_blocks_the_key _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let created = create_key harness ~token in
  ignore (current_user harness ~token:created.secret |> ok);
  let revoked = revoke harness ~token created.api_key.id |> ok in
  assert_bool "revokedAt is set" (Option.is_some revoked.revoked_at);
  expect_status 401 (current_user harness ~token:created.secret)

let test_unknown_and_malformed_keys _ =
  let harness = Harness.create () in
  (* A key-looking credential never falls back to the JWT verifier. *)
  expect_status 401 (current_user harness ~token:"osk_not-a-real-key");
  (* A malformed credential is rejected too. *)
  expect_status 401 (current_user harness ~token:"garbage")

let test_expired_key_is_rejected _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let created = create_key ~name:"old" ~expires_at:Ptime.epoch harness ~token in
  expect_status 401 (current_user harness ~token:created.secret)

let test_cannot_revoke_another_users_key _ =
  let harness = Harness.create () in
  let alice = register harness ~username:"alice" ~email:"alice@example.com" in
  let bob = register harness ~username:"bob" ~email:"bob@example.com" in
  let created = create_key harness ~token:alice in
  expect_status 404 (revoke harness ~token:bob created.api_key.id);
  (* The key still belongs to alice and remains listed. *)
  assert_equal 1 (List.length (list_keys harness ~token:alice |> ok))

let test_name_is_required _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  expect_status 422
    (run
       (call
          (Harness.client ~token harness)
          (Api_key_api.create_api_key ())
          { Api_key_dto.name = ""; expires_at = None }))

let test_requires_authentication _ =
  let harness = Harness.create () in
  expect_status 401
    (run (call (Harness.client harness) (Api_key_api.list_api_keys ()) ()));
  expect_status 401
    (run
       (call (Harness.client harness)
          (Api_key_api.create_api_key ())
          { Api_key_dto.name = "ci"; expires_at = None }))

let suite =
  "api_key"
  >::: [
         "create, authenticate, and list" >:: test_create_authenticates_and_lists;
         "secret shown once and prefix" >:: test_secret_shown_once_and_prefix;
         "revoke blocks the key" >:: test_revoke_blocks_the_key;
         "unknown and malformed keys" >:: test_unknown_and_malformed_keys;
         "expired key is rejected" >:: test_expired_key_is_rejected;
         "cannot revoke another user's key" >:: test_cannot_revoke_another_users_key;
         "name is required" >:: test_name_is_required;
         "requires authentication" >:: test_requires_authentication;
       ]

let () = run_test_tt_main suite

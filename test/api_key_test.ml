open OUnit2

(* Machine-credential flows through the full application handler over in-memory ports. *)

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

let list_at path json =
  match at path json with
  | `List values -> values
  | _ -> assert_failure ("expected a list at " ^ String.concat "." path)

(* Identifiers cross the wire as strings; URLs use the numeric form. *)
let id_at path json = int_of_string (string_at path json)
let has_field name = function `Assoc fields -> List.mem_assoc name fields | _ -> false

module Http_assert = Orest_web_testing.Http_assert

let expect_status = Http_assert.status

let register harness ~username ~email =
  let reply =
    Harness.send harness ~method_:`POST "/api/users"
      ~json:
        (Printf.sprintf
           {|{"user":{"username":"%s","email":"%s","password":"password123"}}|} username
           email)
  in
  expect_status 201 reply;
  string_at [ "user"; "token" ] (Harness.json reply)

let create_key ?(name = "ci") harness ~token =
  let reply =
    Harness.send harness ~token ~method_:`POST "/api/api-keys"
      ~json:(Printf.sprintf {|{"name":"%s"}|} name)
  in
  expect_status 201 reply;
  ( id_at [ "apiKey"; "id" ] (Harness.json reply),
    string_at [ "secret" ] (Harness.json reply) )

let test_create_authenticates_and_lists _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let key_id, secret = create_key harness ~token in
  assert_bool "secret is prefixed" (String.starts_with ~prefix:"osk_" secret);
  (* The key works as a bearer credential on an ordinary endpoint. *)
  let me = Harness.send harness ~token:secret "/api/user" in
  expect_status 200 me;
  assert_equal "alice@example.com" (string_at [ "user"; "email" ] (Harness.json me));
  (* Listing returns metadata only, never the secret. *)
  let listed = Harness.send harness ~token "/api/api-keys" in
  expect_status 200 listed;
  let keys = list_at [ "apiKeys" ] (Harness.json listed) in
  assert_equal 1 (List.length keys);
  assert_equal key_id (id_at [ "id" ] (List.hd keys));
  assert_bool "list omits the secret" (not (has_field "secret" (List.hd keys)));
  assert_bool "list response omits the secret"
    (not (has_field "secret" (Harness.json listed)))

let test_secret_shown_once_and_prefix _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let _, secret = create_key harness ~token in
  let listed = Harness.json (Harness.send harness ~token "/api/api-keys") in
  let key = List.hd (list_at [ "apiKeys" ] listed) in
  let prefix = string_at [ "prefix" ] key in
  assert_bool "prefix identifies the key"
    (String.starts_with ~prefix secret && String.length prefix < String.length secret)

let test_revoke_blocks_the_key _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let key_id, secret = create_key harness ~token in
  expect_status 200 (Harness.send harness ~token:secret "/api/user");
  let revoked =
    Harness.send harness ~token ~method_:`DELETE
      (Printf.sprintf "/api/api-keys/%d" key_id)
  in
  expect_status 200 revoked;
  assert_bool "revokedAt is set" (member "revokedAt" (Harness.json revoked) <> `Null);
  expect_status 401 (Harness.send harness ~token:secret "/api/user")

let test_unknown_and_malformed_keys _ =
  let harness = Harness.create () in
  (* A key-looking credential never falls back to the JWT verifier. *)
  expect_status 401 (Harness.send harness ~token:"osk_not-a-real-key" "/api/user");
  (* A malformed credential is rejected too. *)
  expect_status 401 (Harness.send harness ~token:"garbage" "/api/user")

let test_expired_key_is_rejected _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let reply =
    Harness.send harness ~token ~method_:`POST "/api/api-keys"
      ~json:{|{"name":"old","expiresAt":"1970-01-01T00:00:00Z"}|}
  in
  expect_status 201 reply;
  let secret = string_at [ "secret" ] (Harness.json reply) in
  expect_status 401 (Harness.send harness ~token:secret "/api/user")

let test_cannot_revoke_another_users_key _ =
  let harness = Harness.create () in
  let alice = register harness ~username:"alice" ~email:"alice@example.com" in
  let bob = register harness ~username:"bob" ~email:"bob@example.com" in
  let key_id, _ = create_key harness ~token:alice in
  let reply =
    Harness.send harness ~token:bob ~method_:`DELETE
      (Printf.sprintf "/api/api-keys/%d" key_id)
  in
  expect_status 404 reply;
  (* The key still belongs to alice and remains listed. *)
  let listed = Harness.json (Harness.send harness ~token:alice "/api/api-keys") in
  assert_equal 1 (List.length (list_at [ "apiKeys" ] listed))

let test_name_is_required _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  expect_status 422
    (Harness.send harness ~token ~method_:`POST "/api/api-keys" ~json:{|{"name":""}|})

let test_requires_authentication _ =
  let harness = Harness.create () in
  expect_status 401 (Harness.send harness "/api/api-keys");
  expect_status 401
    (Harness.send harness ~method_:`POST "/api/api-keys" ~json:{|{"name":"ci"}|})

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

open OUnit2

(* Registry flows through the full application handler over in-memory ports. *)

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

let int_at path json =
  match at path json with
  | `Int value -> value
  | `Intlit value -> int_of_string value
  | _ -> assert_failure ("expected an integer at " ^ String.concat "." path)

let bool_at path json =
  match at path json with
  | `Bool value -> value
  | _ -> assert_failure ("expected a boolean at " ^ String.concat "." path)

let list_at path json =
  match at path json with
  | `List values -> values
  | _ -> assert_failure ("expected a list at " ^ String.concat "." path)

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

let body fields = Yojson.Safe.to_string (`Assoc fields)
let str value = `String value
let int value = `Int value

let create_entry harness ~token ~kind ~name ~content =
  Harness.send harness ~token ~method_:`POST "/api/registry/entries"
    ~json:
      (body
         [
           ("kind", str kind);
           ("name", str name);
           ("content", str content);
           ("description", str "test entry");
         ])

let save harness ~token ~entry_id ?base_version content =
  let fields =
    [ ("content", str content); ("message", str "edit") ]
    @
    match base_version with
    | None -> []
    | Some version -> [ ("baseVersion", int version) ]
  in
  Harness.send harness ~token ~method_:`POST
    (Printf.sprintf "/api/registry/entries/%s/versions" entry_id)
    ~json:(body fields)

let test_lifecycle _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let created =
    create_entry harness ~token ~kind:"prompt" ~name:"support-reply" ~content:"Hello"
  in
  expect_status 201 created;
  let created_json = Harness.json created in
  let entry_id = string_of_int (int_at [ "entry"; "id" ] created_json) in
  assert_equal "prompt" (string_at [ "entry"; "kind" ] created_json);
  assert_equal "support-reply" (string_at [ "entry"; "name" ] created_json);
  assert_equal 1 (int_at [ "latest"; "number" ] created_json);
  assert_equal [] (list_at [ "tags" ] created_json);

  (* A changed save appends version 2. *)
  let second = save harness ~token ~entry_id "Hello there" in
  expect_status 200 second;
  assert_bool "changed save creates a version"
    (bool_at [ "created" ] (Harness.json second));
  assert_equal 2 (int_at [ "version" ] (Harness.json second));

  (* An identical save is a no-op and returns the existing version. *)
  let noop = save harness ~token ~entry_id "Hello there" in
  expect_status 200 noop;
  assert_bool "no-op save does not create a version"
    (not (bool_at [ "created" ] (Harness.json noop)));
  assert_equal 2 (int_at [ "version" ] (Harness.json noop));

  (* A stale base version conflicts. *)
  let stale = save harness ~token ~entry_id ~base_version:1 "Hello again" in
  expect_status 409 stale;

  (* Versions are newest first. *)
  let versions =
    Harness.send harness ~token
      (Printf.sprintf "/api/registry/entries/%s/versions" entry_id)
  in
  expect_status 200 versions;
  let numbers =
    list_at [ "versions" ] (Harness.json versions)
    |> List.map (fun version -> int_at [ "number" ] version)
  in
  assert_equal [ 2; 1 ] numbers

let test_tags_and_resolution _ =
  let harness = Harness.create () in
  let token = register harness ~username:"bob" ~email:"bob@example.com" in
  let created =
    create_entry harness ~token ~kind:"config" ~name:"database" ~content:"dev-values"
  in
  let entry_id = string_of_int (int_at [ "entry"; "id" ] (Harness.json created)) in

  (* Free-form tag assignment creates the tag implicitly. *)
  let assigned =
    Harness.send harness ~token ~method_:`PUT
      (Printf.sprintf "/api/registry/entries/%s/tags/prod" entry_id)
      ~json:(body [ ("version", int 1) ])
  in
  expect_status 200 assigned;
  let tags = list_at [ "tags" ] (Harness.json assigned) in
  assert_equal 1 (List.length tags);
  assert_equal "prod" (string_at [ "tag" ] (List.hd tags));
  assert_equal 1 (int_at [ "version" ] (List.hd tags));

  let resolved =
    Harness.send harness ~token
      (Printf.sprintf "/api/registry/entries/%s/resolve?tag=prod" entry_id)
  in
  expect_status 200 resolved;
  assert_equal "dev-values" (string_at [ "content" ] (Harness.json resolved));

  (* An unassigned tag is not found. *)
  let missing =
    Harness.send harness ~token
      (Printf.sprintf "/api/registry/entries/%s/resolve?tag=staging" entry_id)
  in
  expect_status 404 missing;

  (* Tags are listed across entries. *)
  let listed = Harness.send harness ~token "/api/registry/tags" in
  expect_status 200 listed;
  assert_equal [ `String "prod" ] (list_at [ "tags" ] (Harness.json listed));

  (* Deleting a tag removes it everywhere. *)
  expect_status 204
    (Harness.send harness ~token ~method_:`DELETE "/api/registry/tags/prod");
  expect_status 404
    (Harness.send harness ~token
       (Printf.sprintf "/api/registry/entries/%s/resolve?tag=prod" entry_id))

let test_authorization_and_conflicts _ =
  let harness = Harness.create () in
  expect_status 401 (Harness.send harness "/api/registry/entries");
  let token = register harness ~username:"carol" ~email:"carol@example.com" in
  let first =
    create_entry harness ~token ~kind:"template" ~name:"welcome" ~content:"Hi"
  in
  expect_status 201 first;
  let duplicate =
    create_entry harness ~token ~kind:"template" ~name:"welcome" ~content:"Hi again"
  in
  expect_status 409 duplicate

let test_description_update_keeps_versions _ =
  let harness = Harness.create () in
  let token = register harness ~username:"dave" ~email:"dave@example.com" in
  let created =
    create_entry harness ~token ~kind:"prompt" ~name:"classify" ~content:"one"
  in
  let entry_id = string_of_int (int_at [ "entry"; "id" ] (Harness.json created)) in
  let updated =
    Harness.send harness ~token ~method_:`PATCH
      (Printf.sprintf "/api/registry/entries/%s" entry_id)
      ~json:(body [ ("description", str "updated") ])
  in
  expect_status 200 updated;
  assert_equal "updated" (string_at [ "description" ] (Harness.json updated));
  let versions =
    Harness.send harness ~token
      (Printf.sprintf "/api/registry/entries/%s/versions" entry_id)
  in
  assert_equal 1 (List.length (list_at [ "versions" ] (Harness.json versions)))

let suite =
  "registry"
  >::: [
         "lifecycle" >:: test_lifecycle;
         "tags and resolution" >:: test_tags_and_resolution;
         "authorization and conflicts" >:: test_authorization_and_conflicts;
         "description update keeps versions" >:: test_description_update_keeps_versions;
       ]

let () = run_test_tt_main suite

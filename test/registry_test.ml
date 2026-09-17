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

(* Identifier fields cross the wire as strings; URLs still use the numeric form. *)
let id_at path json = int_of_string (string_at path json)

let bool_at path json =
  match at path json with
  | `Bool value -> value
  | _ -> assert_failure ("expected a boolean at " ^ String.concat "." path)

let list_at path json =
  match at path json with
  | `List values -> values
  | _ -> assert_failure ("expected a list at " ^ String.concat "." path)

(* A list of identifier strings, as integers for comparison. *)
let ids_at path json =
  list_at path json
  |> List.map (function
    | `String value -> int_of_string value
    | `Int value -> value
    | _ -> assert_failure ("expected an identifier list at " ^ String.concat "." path))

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

let default_project harness ~token =
  let json = Harness.json (Harness.send harness ~token "/api/me") in
  match list_at [ "projects" ] json with
  | project :: _ -> id_at [ "id" ] project
  | [] -> assert_failure "expected the user to have a default project"

let body fields = Yojson.Safe.to_string (`Assoc fields)
let str value = `String value
let int value = `Int value

let create_entry harness ~token ~project ~kind ~name ~content =
  Harness.send harness ~token ~method_:`POST
    (Printf.sprintf "/api/projects/%d/entries" project)
    ~json:
      (body
         [
           ("kind", str kind);
           ("name", str name);
           ("content", str content);
           ("description", str "test entry");
         ])

let save harness ~token ~project ~entry_id ?base_version content =
  let fields =
    [ ("content", str content); ("message", str "edit") ]
    @
    match base_version with
    | None -> []
    | Some version -> [ ("baseVersion", int version) ]
  in
  Harness.send harness ~token ~method_:`POST
    (Printf.sprintf "/api/projects/%d/entries/%s/versions" project entry_id)
    ~json:(body fields)

let test_lifecycle _ =
  let harness = Harness.create () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let project = default_project harness ~token in
  let created =
    create_entry harness ~token ~project ~kind:"prompt" ~name:"support-reply"
      ~content:"Hello"
  in
  expect_status 201 created;
  let created_json = Harness.json created in
  let entry_id = string_of_int (id_at [ "entry"; "id" ] created_json) in
  assert_equal "prompt" (string_at [ "entry"; "kind" ] created_json);
  assert_equal "support-reply" (string_at [ "entry"; "name" ] created_json);
  assert_equal 1 (int_at [ "latest"; "number" ] created_json);
  assert_equal [] (list_at [ "tags" ] created_json);

  (* A changed save appends version 2. *)
  let second = save harness ~token ~project ~entry_id "Hello there" in
  expect_status 200 second;
  assert_bool "changed save creates a version"
    (bool_at [ "created" ] (Harness.json second));
  assert_equal 2 (int_at [ "version" ] (Harness.json second));

  (* An identical save is a no-op and returns the existing version. *)
  let noop = save harness ~token ~project ~entry_id "Hello there" in
  expect_status 200 noop;
  assert_bool "no-op save does not create a version"
    (not (bool_at [ "created" ] (Harness.json noop)));
  assert_equal 2 (int_at [ "version" ] (Harness.json noop));

  (* A stale base version conflicts. *)
  let stale = save harness ~token ~project ~entry_id ~base_version:1 "Hello again" in
  expect_status 409 stale;

  (* Versions are newest first. *)
  let versions =
    Harness.send harness ~token
      (Printf.sprintf "/api/projects/%d/entries/%s/versions" project entry_id)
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
  let project = default_project harness ~token in
  let created =
    create_entry harness ~token ~project ~kind:"config" ~name:"database"
      ~content:"dev-values"
  in
  let entry_id = string_of_int (id_at [ "entry"; "id" ] (Harness.json created)) in

  (* Free-form tag assignment creates the tag implicitly. *)
  let assigned =
    Harness.send harness ~token ~method_:`PUT
      (Printf.sprintf "/api/projects/%d/entries/%s/tags/prod" project entry_id)
      ~json:(body [ ("version", int 1) ])
  in
  expect_status 200 assigned;
  let tags = list_at [ "tags" ] (Harness.json assigned) in
  assert_equal 1 (List.length tags);
  assert_equal "prod" (string_at [ "tag" ] (List.hd tags));
  assert_equal 1 (int_at [ "version" ] (List.hd tags));

  let resolved =
    Harness.send harness ~token
      (Printf.sprintf "/api/projects/%d/entries/%s/resolve?tag=prod" project entry_id)
  in
  expect_status 200 resolved;
  assert_equal "dev-values" (string_at [ "content" ] (Harness.json resolved));

  (* An unassigned tag is not found. *)
  let missing =
    Harness.send harness ~token
      (Printf.sprintf "/api/projects/%d/entries/%s/resolve?tag=staging" project entry_id)
  in
  expect_status 404 missing

let test_authorization_and_conflicts _ =
  let harness = Harness.create () in
  expect_status 401 (Harness.send harness "/api/projects/1/entries");
  let token = register harness ~username:"carol" ~email:"carol@example.com" in
  let project = default_project harness ~token in
  let first =
    create_entry harness ~token ~project ~kind:"template" ~name:"welcome" ~content:"Hi"
  in
  expect_status 201 first;
  let duplicate =
    create_entry harness ~token ~project ~kind:"template" ~name:"welcome"
      ~content:"Hi again"
  in
  expect_status 409 duplicate

let test_description_update_keeps_versions _ =
  let harness = Harness.create () in
  let token = register harness ~username:"dave" ~email:"dave@example.com" in
  let project = default_project harness ~token in
  let created =
    create_entry harness ~token ~project ~kind:"prompt" ~name:"classify" ~content:"one"
  in
  let entry_id = string_of_int (id_at [ "entry"; "id" ] (Harness.json created)) in
  let updated =
    Harness.send harness ~token ~method_:`PATCH
      (Printf.sprintf "/api/projects/%d/entries/%s" project entry_id)
      ~json:(body [ ("description", str "updated") ])
  in
  expect_status 200 updated;
  assert_equal "updated" (string_at [ "description" ] (Harness.json updated));
  let versions =
    Harness.send harness ~token
      (Printf.sprintf "/api/projects/%d/entries/%s/versions" project entry_id)
  in
  assert_equal 1 (List.length (list_at [ "versions" ] (Harness.json versions)))

let test_workspace_and_scoped_routes _ =
  let harness = Harness.create () in
  let owner = register harness ~username:"erin" ~email:"erin@example.com" in
  let member_token = register harness ~username:"frank" ~email:"frank@example.com" in
  let member_id =
    id_at [ "id" ] (Harness.json (Harness.send harness ~token:member_token "/api/me"))
  in
  let team =
    Harness.send harness ~token:owner ~method_:`POST "/api/teams"
      ~json:(body [ ("slug", str "core"); ("name", str "Core") ])
  in
  expect_status 201 team;
  let team_id = id_at [ "id" ] (Harness.json team) in
  let project =
    Harness.send harness ~token:owner ~method_:`POST
      (Printf.sprintf "/api/teams/%d/projects" team_id)
      ~json:(body [ ("slug", str "checkout"); ("name", str "Checkout") ])
  in
  expect_status 201 project;
  let project_id = id_at [ "id" ] (Harness.json project) in

  (* A non-member cannot see the project's entries. *)
  expect_status 404
    (Harness.send harness ~token:member_token
       (Printf.sprintf "/api/projects/%d/entries" project_id));

  let created =
    Harness.send harness ~token:owner ~method_:`POST
      (Printf.sprintf "/api/projects/%d/entries" project_id)
      ~json:
        (body
           [
             ("kind", str "config");
             ("name", str "gateway");
             ("content", str "{}");
             ("format", str "json");
           ])
  in
  expect_status 201 created;
  let created_json = Harness.json created in
  let entry_id = id_at [ "entry"; "id" ] created_json in
  assert_equal project_id (id_at [ "entry"; "projectId" ] created_json);

  (* The catalogue marks prod protected, and captures the owner as a member. *)
  expect_status 200
    (Harness.send harness ~token:owner ~method_:`PUT
       (Printf.sprintf "/api/projects/%d/tags/prod" project_id)
       ~json:(body [ ("protected", `Bool true) ]));
  expect_status 200
    (Harness.send harness ~token:owner ~method_:`PUT
       (Printf.sprintf "/api/projects/%d/members/%d" project_id member_id)
       ~json:(body [ ("role", str "member") ]));

  (* The member can read, but only an admin may move a protected tag. *)
  expect_status 200
    (Harness.send harness ~token:member_token
       (Printf.sprintf "/api/projects/%d/entries" project_id));
  expect_status 403
    (Harness.send harness ~token:member_token ~method_:`PUT
       (Printf.sprintf "/api/projects/%d/entries/%d/tags/prod" project_id entry_id)
       ~json:(body [ ("version", int 1) ]));
  expect_status 200
    (Harness.send harness ~token:member_token ~method_:`PUT
       (Printf.sprintf "/api/projects/%d/entries/%d/tags/dev" project_id entry_id)
       ~json:(body [ ("version", int 1) ]));

  (* The project tag catalogue is the canonical tag surface and is distinct from an
     entry's assignments. *)
  let tags =
    Harness.send harness ~token:owner
      (Printf.sprintf "/api/projects/%d/tags" project_id)
  in
  expect_status 200 tags;
  let names =
    list_at [ "tags" ] (Harness.json tags)
    |> List.map (fun tag -> string_at [ "name" ] tag)
  in
  assert_equal [ "prod" ] names;
  expect_status 204
    (Harness.send harness ~token:owner ~method_:`DELETE
       (Printf.sprintf "/api/projects/%d/tags/prod" project_id))

let verbs_of json =
  list_at [ "activity" ] json |> List.map (fun event -> string_at [ "verb" ] event)

let test_activity_feed _ =
  let harness = Harness.create () in
  let token = register harness ~username:"gina" ~email:"gina@example.com" in
  let project = default_project harness ~token in
  let created =
    create_entry harness ~token ~project ~kind:"config" ~name:"feed" ~content:"one"
  in
  expect_status 201 created;
  let created_json = Harness.json created in
  let project_id = id_at [ "entry"; "projectId" ] created_json in
  let entry_id = string_of_int (id_at [ "entry"; "id" ] created_json) in

  expect_status 200 (save harness ~token ~project:project_id ~entry_id "two");
  expect_status 200
    (Harness.send harness ~token ~method_:`PUT
       (Printf.sprintf "/api/projects/%d/entries/%s/tags/dev" project_id entry_id)
       ~json:(body [ ("version", int 2) ]));
  expect_status 200
    (Harness.send harness ~token ~method_:`PATCH
       (Printf.sprintf "/api/projects/%d/entries/%s" project_id entry_id)
       ~json:(body [ ("status", str "archived") ]));

  let feed =
    Harness.send harness ~token (Printf.sprintf "/api/projects/%d/activity" project_id)
  in
  expect_status 200 feed;
  let verbs = verbs_of (Harness.json feed) in
  assert_equal ~printer:(fun value -> value) "entry.archived" (List.hd verbs);
  List.iter
    (fun verb -> assert_bool (verb ^ " recorded") (List.mem verb verbs))
    [ "entry.created"; "version.saved"; "tag.assigned"; "entry.archived" ];

  (* The summary names the version, so the tag history is readable on its own. *)
  let tag_summary =
    list_at [ "activity" ] (Harness.json feed)
    |> List.find (fun event -> String.equal "tag.assigned" (string_at [ "verb" ] event))
    |> fun event -> string_at [ "summary" ] event
  in
  assert_equal "Assigned tag \"dev\" to version 2" tag_summary;

  let entry_feed =
    Harness.send harness ~token
      (Printf.sprintf "/api/projects/%d/entries/%s/activity" project_id entry_id)
  in
  expect_status 200 entry_feed;
  assert_equal (List.length verbs) (List.length (verbs_of (Harness.json entry_feed)))

let test_comments _ =
  let harness = Harness.create () in
  let author = register harness ~username:"hana" ~email:"hana@example.com" in
  let outsider = register harness ~username:"ivan" ~email:"ivan@example.com" in
  let project = default_project harness ~token:author in
  let created =
    create_entry harness ~token:author ~project ~kind:"prompt" ~name:"discuss"
      ~content:"x"
  in
  let created_json = Harness.json created in
  let project_id = id_at [ "entry"; "projectId" ] created_json in
  let entry_id = string_of_int (id_at [ "entry"; "id" ] created_json) in
  let comments_path =
    Printf.sprintf "/api/projects/%d/entries/%s/comments" project_id entry_id
  in

  let comment =
    Harness.send harness ~token:author ~method_:`POST comments_path
      ~json:(body [ ("body", str "please review"); ("version", int 1) ])
  in
  expect_status 201 comment;
  let comment_json = Harness.json comment in
  let comment_id = id_at [ "id" ] comment_json in
  assert_equal "please review" (string_at [ "body" ] comment_json);
  assert_equal 1 (int_at [ "version" ] comment_json);

  let listed = Harness.send harness ~token:author comments_path in
  expect_status 200 listed;
  assert_equal 1 (List.length (list_at [ "comments" ] (Harness.json listed)));

  (* Only the author may edit. *)
  expect_status 404
    (Harness.send harness ~token:outsider ~method_:`PATCH
       (Printf.sprintf "/api/projects/%d/comments/%d" project_id comment_id)
       ~json:(body [ ("body", str "nope") ]));
  let updated =
    Harness.send harness ~token:author ~method_:`PATCH
      (Printf.sprintf "/api/projects/%d/comments/%d" project_id comment_id)
      ~json:(body [ ("body", str "please review soon") ])
  in
  expect_status 200 updated;
  assert_equal "please review soon" (string_at [ "body" ] (Harness.json updated));

  (* Resolve toggles the resolved timestamp. *)
  let resolved =
    Harness.send harness ~token:author ~method_:`POST
      (Printf.sprintf "/api/projects/%d/comments/%d/resolve" project_id comment_id)
  in
  expect_status 200 resolved;
  assert_bool "resolved timestamp set"
    (match at [ "resolvedAt" ] (Harness.json resolved) with
    | `String _ -> true
    | _ -> false);
  expect_status 200
    (Harness.send harness ~token:author ~method_:`POST
       (Printf.sprintf "/api/projects/%d/comments/%d/unresolve" project_id comment_id));

  (* An outsider cannot see the entry's comments. *)
  expect_status 404 (Harness.send harness ~token:outsider comments_path);

  (* The comment shows up in the activity feed. *)
  let feed =
    Harness.send harness ~token:author
      (Printf.sprintf "/api/projects/%d/activity" project_id)
  in
  assert_bool "comment.created recorded"
    (List.mem "comment.created" (verbs_of (Harness.json feed)));

  expect_status 204
    (Harness.send harness ~token:author ~method_:`DELETE
       (Printf.sprintf "/api/projects/%d/comments/%d" project_id comment_id));
  expect_status 200 (Harness.send harness ~token:author comments_path);
  let after = Harness.send harness ~token:author comments_path in
  assert_equal 0 (List.length (list_at [ "comments" ] (Harness.json after)))

let test_ownership_and_stars _ =
  let harness = Harness.create () in
  let owner = register harness ~username:"jill" ~email:"jill@example.com" in
  let peer = register harness ~username:"kyle" ~email:"kyle@example.com" in
  let owner_id =
    id_at [ "id" ] (Harness.json (Harness.send harness ~token:owner "/api/me"))
  in
  let peer_id =
    id_at [ "id" ] (Harness.json (Harness.send harness ~token:peer "/api/me"))
  in
  let project = default_project harness ~token:owner in
  let created =
    create_entry harness ~token:owner ~project ~kind:"config" ~name:"owned" ~content:"x"
  in
  let created_json = Harness.json created in
  let project_id = id_at [ "entry"; "projectId" ] created_json in
  let entry_id = id_at [ "entry"; "id" ] created_json in
  let base = Printf.sprintf "/api/projects/%d/entries/%d" project_id entry_id in

  (* The creator becomes an owner. *)
  assert_equal [ owner_id ] (ids_at [ "owners" ] created_json);

  (* Owners can be added and removed. *)
  let added =
    Harness.send harness ~token:owner ~method_:`POST
      (Printf.sprintf "%s/owners/%d" base peer_id)
  in
  expect_status 200 added;
  assert_bool "peer is an owner"
    (List.mem peer_id (ids_at [ "owners" ] (Harness.json added)));
  let removed =
    Harness.send harness ~token:owner ~method_:`DELETE
      (Printf.sprintf "%s/owners/%d" base peer_id)
  in
  expect_status 200 removed;
  assert_bool "peer removed"
    (not (List.mem peer_id (ids_at [ "owners" ] (Harness.json removed))));

  (* Star and watch are per user. *)
  let starred = Harness.send harness ~token:owner ~method_:`POST (base ^ "/star") in
  expect_status 200 starred;
  assert_bool "starred" (bool_at [ "starred" ] (Harness.json starred));
  let watched = Harness.send harness ~token:owner ~method_:`POST (base ^ "/watch") in
  expect_status 200 watched;
  assert_equal [ owner_id ] (ids_at [ "watchers" ] (Harness.json watched));

  (* The starred filter is scoped to the caller. *)
  let filtered =
    Harness.send harness ~token:owner
      (Printf.sprintf "/api/projects/%d/entries?starred=true" project_id)
  in
  expect_status 200 filtered;
  assert_equal 1 (List.length (list_at [ "entries" ] (Harness.json filtered)));
  expect_status 200
    (Harness.send harness ~token:owner ~method_:`DELETE (base ^ "/star"));
  let cleared =
    Harness.send harness ~token:owner
      (Printf.sprintf "/api/projects/%d/entries?starred=true" project_id)
  in
  assert_equal 0 (List.length (list_at [ "entries" ] (Harness.json cleared)));

  let unwatched =
    Harness.send harness ~token:owner ~method_:`DELETE (base ^ "/watch")
  in
  expect_status 200 unwatched;
  assert_equal [] (ids_at [ "watchers" ] (Harness.json unwatched));

  (* Owner changes are recorded in the feed. *)
  let feed =
    Harness.send harness ~token:owner
      (Printf.sprintf "/api/projects/%d/activity" project_id)
  in
  let verbs = verbs_of (Harness.json feed) in
  assert_bool "owner.added recorded" (List.mem "owner.added" verbs);
  assert_bool "owner.removed recorded" (List.mem "owner.removed" verbs)

let test_user_directory _ =
  let harness = Harness.create () in
  let owner = register harness ~username:"helen" ~email:"helen@example.com" in
  let colleague = register harness ~username:"ivan" ~email:"ivan@example.com" in
  let colleague_id =
    id_at [ "id" ] (Harness.json (Harness.send harness ~token:colleague "/api/me"))
  in
  let team =
    Harness.send harness ~token:owner ~method_:`POST "/api/teams"
      ~json:(body [ ("slug", str "directory"); ("name", str "Directory") ])
  in
  expect_status 201 team;
  let team_id = id_at [ "id" ] (Harness.json team) in
  let project =
    Harness.send harness ~token:owner ~method_:`POST
      (Printf.sprintf "/api/teams/%d/projects" team_id)
      ~json:(body [ ("slug", str "listing"); ("name", str "Listing") ])
  in
  expect_status 201 project;
  let project_id = id_at [ "id" ] (Harness.json project) in

  (* The creator is captured as a project member, so they resolve to a name. *)
  let before =
    Harness.send harness ~token:owner
      (Printf.sprintf "/api/projects/%d/users" project_id)
  in
  expect_status 200 before;
  let before_users = list_at [ "users" ] (Harness.json before) in
  assert_equal 1 (List.length before_users);
  assert_equal "helen" (string_at [ "username" ] (List.hd before_users));
  (* The directory carries the address a member types to pick an owner. *)
  assert_equal "helen@example.com"
    (string_at [ "email" ] (List.hd before_users));

  expect_status 200
    (Harness.send harness ~token:owner ~method_:`PUT
       (Printf.sprintf "/api/teams/%d/members/%d" team_id colleague_id)
       ~json:(body [ ("role", str "member") ]));
  expect_status 200
    (Harness.send harness ~token:owner ~method_:`PUT
       (Printf.sprintf "/api/projects/%d/members/%d" project_id colleague_id)
       ~json:(body [ ("role", str "member") ]));

  let usernames_of reply =
    list_at [ "users" ] (Harness.json reply)
    |> List.map (fun user -> string_at [ "username" ] user)
  in
  let project_users =
    Harness.send harness ~token:owner
      (Printf.sprintf "/api/projects/%d/users" project_id)
  in
  expect_status 200 project_users;
  let project_usernames = usernames_of project_users in
  assert_bool "project owner listed" (List.mem "helen" project_usernames);
  assert_bool "project colleague listed" (List.mem "ivan" project_usernames);

  let team_users =
    Harness.send harness ~token:owner (Printf.sprintf "/api/teams/%d/users" team_id)
  in
  expect_status 200 team_users;
  assert_equal ~printer:(String.concat ", ") [ "helen"; "ivan" ]
    (List.sort String.compare (usernames_of team_users));

  (* A non-member cannot enumerate the directory. *)
  let outsider = register harness ~username:"judy" ~email:"judy@example.com" in
  expect_status 404
    (Harness.send harness ~token:outsider
       (Printf.sprintf "/api/projects/%d/users" project_id))

let suite =
  "registry"
  >::: [
         "lifecycle" >:: test_lifecycle;
         "tags and resolution" >:: test_tags_and_resolution;
         "authorization and conflicts" >:: test_authorization_and_conflicts;
         "description update keeps versions" >:: test_description_update_keeps_versions;
         "workspace and scoped routes" >:: test_workspace_and_scoped_routes;
         "activity feed" >:: test_activity_feed;
         "comments" >:: test_comments;
         "ownership and stars" >:: test_ownership_and_stars;
         "user directory" >:: test_user_directory;
       ]

let () = run_test_tt_main suite

open OUnit2

(* End-to-end requests through the full application handler over in-memory ports. *)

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

let harness () =
  Harness.create
    ~env:
      [
        ("MAX_JSON_BODY_BYTES", "256");
        ("PUBLIC_TODOS_URL", "http://api.test/todos");
        ("CORS_ALLOW_ORIGIN", "http://app.test");
      ]
    ()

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

let test_health_and_unknown_routes _ =
  let harness = harness () in
  let live = Harness.send harness "/health/live" in
  expect_status 200 live;
  Http_assert.json (`Assoc [ ("status", `String "up") ]) live;
  expect_status 200 (Harness.send harness "/health/ready");
  let missing = Harness.send harness "/nowhere" in
  expect_status 404 missing;
  Http_assert.json (`Assoc [ ("error", `String "route") ]) missing;
  let wrong_method = Harness.send harness ~method_:`PATCH "/todos" in
  expect_status 405 wrong_method;
  Http_assert.header ~name:"allow" "GET, HEAD, POST, DELETE" wrong_method;
  Http_assert.json
    (`Assoc
       [ ("error", `String "method not allowed; allowed: GET, HEAD, POST, DELETE") ])
    wrong_method;
  expect_status 200 (Harness.send harness "/openapi.json");
  let specification = Harness.json (Harness.send harness "/openapi.json") in
  assert_equal
    (`List [ `Assoc [ ("url", `String "http://localhost:8080") ] ])
    (at [ "servers" ] specification);
  let head = Harness.send harness ~method_:`HEAD "/todos" in
  expect_status 200 head;
  assert_equal "" head.body;
  let unavailable () =
    App_effect.fail
      (App_error.infrastructure_failure ~component:"postgresql"
         ~operation:"database.readiness" ~kind:App_error.Unavailable
         ~diagnostic:"connection refused")
  in
  let degraded = Harness.create ~readiness:unavailable () in
  let ready = Harness.send degraded "/health/ready" in
  expect_status 503 ready;
  Http_assert.json (`Assoc [ ("status", `String "down") ]) ready

let test_cors_and_preflight _ =
  let harness = harness () in
  let preflight = Harness.send harness ~method_:`OPTIONS "/api/articles" in
  expect_status 204 preflight;
  Http_assert.header ~name:"access-control-allow-origin" "http://app.test" preflight;
  let live = Harness.send harness "/health/live" in
  Http_assert.header ~name:"access-control-allow-origin" "http://app.test" live

let test_todo_lifecycle _ =
  let harness = harness () in
  let created =
    Harness.send harness ~method_:`POST "/todos"
      ~json:{|{"title":"buy milk","order":1}|}
  in
  expect_status 201 created;
  let todo = Harness.json created in
  assert_equal "buy milk" (string_at [ "title" ] todo);
  assert_equal false (bool_at [ "completed" ] todo);
  let url = string_at [ "url" ] todo in
  assert_bool "url uses the configured public base"
    (String.starts_with ~prefix:"http://api.test/todos/" url);
  Http_assert.header ~name:"location" url created;
  let id = List.nth (List.rev (String.split_on_char '/' url)) 0 in
  let listed = Harness.send harness "/todos" in
  expect_status 200 listed;
  assert_equal 1 (List.length (list_at [] (Harness.json listed)));
  expect_status 200 (Harness.send harness ("/todos/" ^ id));
  (* Typed route parameters are decoded by the router and reported by name. *)
  let invalid = Harness.send harness "/todos/abc" in
  expect_status 422 invalid;
  Http_assert.validation ~field:"id" "is invalid" invalid;
  let patched =
    Harness.send harness ~method_:`PATCH ("/todos/" ^ id) ~json:{|{"completed":true}|}
  in
  expect_status 200 patched;
  assert_equal true (bool_at [ "completed" ] (Harness.json patched));
  let blank = Harness.send harness ~method_:`POST "/todos" ~json:{|{"title":"   "}|} in
  expect_status 422 blank;
  Http_assert.validation ~field:"title" "can't be blank" blank;
  let text =
    Harness.send harness ~method_:`POST "/todos"
      ~headers:[ ("Content-Type", "text/plain") ]
      ~json:{|{"title":"x"}|}
  in
  ignore text;
  expect_status 204 (Harness.send harness ~method_:`DELETE ("/todos/" ^ id));
  let gone = Harness.send harness ("/todos/" ^ id) in
  expect_status 404 gone;
  assert_equal "todo not found" (string_at [ "error" ] (Harness.json gone))

let test_unsupported_media_type_and_body_limit _ =
  let harness = harness () in
  let text =
    Dream.request ~method_:`POST ~target:"/todos"
      ~headers:[ ("Content-Type", "text/plain") ]
      {|{"title":"x"}|}
    |> Dream.test harness.handler
  in
  assert_equal 415 (Dream.status text |> Dream.status_to_int);
  (* MAX_JSON_BODY_BYTES is 256 for this harness; the limit is applied by middleware. *)
  let oversized =
    Harness.send harness ~method_:`POST "/todos"
      ~json:(Printf.sprintf {|{"title":"%s"}|} (String.make 300 'x'))
  in
  expect_status 413 oversized;
  assert_equal "request body is too large"
    (string_at [ "error" ] (Harness.json oversized))

let test_realworld_registration_and_authentication _ =
  let harness = harness () in
  let token = register harness ~username:"alice" ~email:"alice@example.com" in
  let duplicate =
    Harness.send harness ~method_:`POST "/api/users"
      ~json:
        {|{"user":{"username":"alice2","email":"alice@example.com","password":"password123"}}|}
  in
  expect_status 409 duplicate;
  assert_equal
    [ `String "has already been taken" ]
    (list_at [ "errors"; "email" ] (Harness.json duplicate));
  let login =
    Harness.send harness ~method_:`POST "/api/users/login"
      ~json:{|{"user":{"email":"alice@example.com","password":"password123"}}|}
  in
  expect_status 200 login;
  assert_equal "alice" (string_at [ "user"; "username" ] (Harness.json login));
  let wrong =
    Harness.send harness ~method_:`POST "/api/users/login"
      ~json:{|{"user":{"email":"alice@example.com","password":"nope"}}|}
  in
  expect_status 401 wrong;
  assert_equal
    [ `String "invalid" ]
    (list_at [ "errors"; "credentials" ] (Harness.json wrong));
  let missing = Harness.send harness "/api/user" in
  expect_status 401 missing;
  assert_equal
    [ `String "is missing" ]
    (list_at [ "errors"; "token" ] (Harness.json missing));
  let forged = Harness.send harness ~token:"not-a-token" "/api/user" in
  expect_status 401 forged;
  let current = Harness.send harness ~token "/api/user" in
  expect_status 200 current;
  assert_equal "alice@example.com"
    (string_at [ "user"; "email" ] (Harness.json current));
  let updated =
    Harness.send harness ~token ~method_:`PUT "/api/user"
      ~json:{|{"user":{"bio":"hi"}}|}
  in
  expect_status 200 updated;
  assert_equal "hi" (string_at [ "user"; "bio" ] (Harness.json updated));
  let malformed = Harness.send harness ~method_:`POST "/api/users/login" ~json:"{" in
  expect_status 422 malformed;
  ignore (list_at [ "errors"; "body" ] (Harness.json malformed))

let test_realworld_articles_comments_and_authorization _ =
  let harness = harness () in
  let alice = register harness ~username:"alice" ~email:"alice@example.com" in
  let bob = register harness ~username:"bob" ~email:"bob@example.com" in
  let created =
    Harness.send harness ~token:alice ~method_:`POST "/api/articles"
      ~json:
        {|{"article":{"title":"Hello World","description":"d","body":"b","tagList":["web","ocaml"]}}|}
  in
  expect_status 201 created;
  let article = Harness.json created in
  let slug = string_at [ "article"; "slug" ] article in
  assert_bool "slug derives from the title"
    (String.starts_with ~prefix:"hello-world" slug);
  assert_equal "alice" (string_at [ "article"; "author"; "username" ] article);
  assert_equal
    [ `String "ocaml"; `String "web" ]
    (list_at [ "article"; "tagList" ] article);
  let anonymous = Harness.send harness ("/api/articles/" ^ slug) in
  expect_status 200 anonymous;
  assert_equal false (bool_at [ "article"; "favorited" ] (Harness.json anonymous));
  assert_equal 1
    (int_at [ "articlesCount" ]
       (Harness.json (Harness.send harness "/api/articles?tag=ocaml")));
  assert_equal 0
    (int_at [ "articlesCount" ]
       (Harness.json (Harness.send harness "/api/articles?tag=other")));
  let bad_limit = Harness.send harness "/api/articles?limit=0" in
  expect_status 422 bad_limit;
  ignore (list_at [ "errors"; "limit" ] (Harness.json bad_limit));
  let favorited =
    Harness.send harness ~token:bob ~method_:`POST
      ("/api/articles/" ^ slug ^ "/favorite")
  in
  expect_status 200 favorited;
  assert_equal true (bool_at [ "article"; "favorited" ] (Harness.json favorited));
  assert_equal 1 (int_at [ "article"; "favoritesCount" ] (Harness.json favorited));
  assert_equal 1
    (int_at [ "articlesCount" ]
       (Harness.json (Harness.send harness "/api/articles?favorited=bob")));
  expect_status 401 (Harness.send harness "/api/articles/feed");
  assert_equal 0
    (int_at [ "articlesCount" ]
       (Harness.json (Harness.send harness ~token:bob "/api/articles/feed")));
  let followed =
    Harness.send harness ~token:bob ~method_:`POST "/api/profiles/alice/follow"
  in
  expect_status 200 followed;
  assert_equal true (bool_at [ "profile"; "following" ] (Harness.json followed));
  assert_equal 1
    (int_at [ "articlesCount" ]
       (Harness.json (Harness.send harness ~token:bob "/api/articles/feed")));
  expect_status 404 (Harness.send harness "/api/profiles/nobody");
  assert_equal
    [ `String "ocaml"; `String "web" ]
    (list_at [ "tags" ] (Harness.json (Harness.send harness "/api/tags")));
  let comment =
    Harness.send harness ~token:bob ~method_:`POST
      ("/api/articles/" ^ slug ^ "/comments")
      ~json:{|{"comment":{"body":"nice"}}|}
  in
  expect_status 201 comment;
  let comment_id = int_at [ "comment"; "id" ] (Harness.json comment) in
  assert_equal 1
    (List.length
       (list_at [ "comments" ]
          (Harness.json (Harness.send harness ("/api/articles/" ^ slug ^ "/comments")))));
  let comment_path = Printf.sprintf "/api/articles/%s/comments/%d" slug comment_id in
  let forbidden = Harness.send harness ~token:alice ~method_:`DELETE comment_path in
  expect_status 403 forbidden;
  assert_equal
    [ `String "forbidden" ]
    (list_at [ "errors"; "comment" ] (Harness.json forbidden));
  expect_status 204 (Harness.send harness ~token:bob ~method_:`DELETE comment_path);
  let not_author =
    Harness.send harness ~token:bob ~method_:`PUT ("/api/articles/" ^ slug)
      ~json:{|{"article":{"title":"Taken over"}}|}
  in
  expect_status 403 not_author;
  expect_status 204
    (Harness.send harness ~token:alice ~method_:`DELETE ("/api/articles/" ^ slug));
  let gone = Harness.send harness ("/api/articles/" ^ slug) in
  expect_status 404 gone;
  assert_equal
    [ `String "not found" ]
    (list_at [ "errors"; "article" ] (Harness.json gone))

let test_handler_exception_uses_realworld_error_format _ =
  let harness =
    Harness.create
      ~configure_ports:
        (Fake_ports.with_tags (fun _ ->
             { Realworld_tag_port.list = (fun () -> failwith "boom") }))
      ()
  in
  let reply = Harness.send harness "/api/tags" in
  expect_status 500 reply;
  assert_equal
    [ `String "internal server error" ]
    (list_at [ "errors"; "server" ] (Harness.json reply))

let test_request_ids_round_trip _ =
  let harness = harness () in
  let id reply = List.assoc_opt "X-Request-Id" reply.Harness.headers in
  let echoed =
    Harness.send harness ~headers:[ ("X-Request-Id", "trace-123") ] "/health/live"
  in
  assert_equal (Some "trace-123") (id echoed);
  (* Router 404s and error responses are correlated too. *)
  (match id (Harness.send harness "/nowhere") with
  | Some generated -> assert_equal 16 (String.length generated)
  | None -> assert_failure "expected a generated request id");
  let unsafe =
    Harness.send harness
      ~headers:[ ("X-Request-Id", "has spaces in it") ]
      "/health/live"
  in
  assert_bool "unsafe inbound ids are replaced" (id unsafe <> Some "has spaces in it");
  assert_bool "a replacement id is still returned" (Option.is_some (id unsafe))

let test_port_override_preserves_store_and_isolation _ =
  let calls = ref [] in
  let harness =
    Harness.create
      ~configure_ports:
        (Fake_ports.with_todos (fun todos ->
             {
               todos with
               find =
                 (fun id ->
                   calls := id :: !calls;
                   todos.find id);
             }))
      ()
  in
  let created =
    Harness.send harness ~method_:`POST "/todos" ~json:{|{"title":"fixture"}|}
  in
  expect_status 201 created;
  let url = string_at [ "url" ] (Harness.json created) in
  let id = List.hd (List.rev (String.split_on_char '/' url)) in
  expect_status 200 (Harness.send harness ("/todos/" ^ id));
  assert_equal [ Int64.of_string id ] !calls;
  assert_equal 1
    (List.length (list_at [] (Harness.json (Harness.send harness "/todos"))));
  (* A second harness owns a fresh store, even when another fixture was customized. *)
  let other = Harness.create () in
  assert_equal [] (list_at [] (Harness.json (Harness.send other "/todos")));
  expect_status 200 (Harness.send harness "/api/tags")

let test_port_override_uses_supplied_ports _ =
  let ports = Fake_ports.create () in
  let called = ref false in
  let harness =
    Harness.create ~ports
      ~configure_ports:(fun original ->
        assert_bool "configure receives the supplied ports" (original == ports);
        called := true;
        Fake_ports.with_tags
          (fun _ ->
            { Realworld_tag_port.list = (fun () -> App_effect.return [ "fixture" ]) })
          original)
      ()
  in
  assert_bool "configure runs during construction" !called;
  assert_equal
    [ `String "fixture" ]
    (list_at [ "tags" ] (Harness.json (Harness.send harness "/api/tags")))

let suite =
  "router"
  >::: [
         "port override preserves store and isolation"
         >:: test_port_override_preserves_store_and_isolation;
         "port override uses supplied ports" >:: test_port_override_uses_supplied_ports;
         "request ids round trip" >:: test_request_ids_round_trip;
         "health and unknown routes" >:: test_health_and_unknown_routes;
         "CORS and preflight" >:: test_cors_and_preflight;
         "todo lifecycle" >:: test_todo_lifecycle;
         "unsupported media type and body limit"
         >:: test_unsupported_media_type_and_body_limit;
         "RealWorld registration and authentication"
         >:: test_realworld_registration_and_authentication;
         "RealWorld articles, comments, and authorization"
         >:: test_realworld_articles_comments_and_authorization;
         "handler exception uses RealWorld error format"
         >:: test_handler_exception_uses_realworld_error_format;
       ]

let () = run_test_tt_main suite

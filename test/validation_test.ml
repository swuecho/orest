open OUnit2

let messages = function
  | Ok _ -> []
  | Error errors ->
      List.map
        (fun ({ Validation.field; message } : Validation.error) -> field, message)
        errors

let test_invalid_registration _ =
  let registration_errors =
    Realworld_user_validation.registration ~email:"not-an-email" ~username:"  "
      ~password:"short"
    |> messages
  in
  assert_equal 3 (List.length registration_errors);
  assert_bool "username error is missing"
    (List.mem ("username", "can't be blank") registration_errors);
  assert_bool "password error is missing"
    (List.mem
       ("password", "is too short (minimum is 8 characters)")
       registration_errors)

let test_valid_registration _ =
  let registration =
    Realworld_user_validation.registration ~email:"  user@example.com "
      ~username:" alice " ~password:"password123"
  in
  match registration with
   | Error _ -> assert_failure "expected registration to be valid"
   | Ok command ->
       assert_equal "user@example.com" (Email.to_string command.email);
       assert_equal "alice" (Username.to_string command.username);
       assert_equal "password123" command.password

let test_empty_update _ =
  assert_equal
    [ "user", "must contain at least one field" ]
    (messages
       (Realworld_user_validation.update ~email:None ~username:None
          ~password:None ~bio:None ~image:None))

let test_valid_article _ =
  match
     Realworld_article_validation.create ~title:"  A title "
       ~description:" description " ~body:" body "
       ~tag_list:[ " ocaml "; "api"; "ocaml" ]
   with
   | Error _ -> assert_failure "expected article to be valid"
   | Ok (Realworld_article_validation.Create article) ->
       assert_equal "A title" article.title;
       assert_equal [ "api"; "ocaml" ] article.tag_list

let test_invalid_pagination _ =
  assert_equal
    [ "limit", "is invalid"; "offset", "is invalid" ]
    (messages
       (Realworld_article_validation.pagination ~limit:(Some "101")
          ~offset:(Some "-1")))

let test_domain_parsing _ =
  assert_equal (Error "is invalid") (Email.parse "invalid");
  assert_equal (Error "can't be blank") (Username.parse "   ");
  assert_equal "hello-typed-world"
    (Slug.to_string (Slug.of_title "Hello, Typed World!"))

let test_todo_request_validation _ =
  let create : Todo_dto.create_request =
    { title = "  Buy milk  "; completed = false; order = 0l }
  in
  (match Todo_dto.validate_create create with
  | Error _ -> assert_failure "expected todo creation to be valid"
  | Ok command -> assert_equal "Buy milk" command.title);
  let patch : Todo_dto.patch_request =
    { title = Some "   "; completed = None; order = None }
  in
  assert_equal [ "title", "can't be blank" ]
    (messages (Todo_dto.validate_patch patch))

let suite =
  "validation"
  >::: [ "invalid registration" >:: test_invalid_registration;
         "valid registration" >:: test_valid_registration;
         "empty update" >:: test_empty_update;
         "valid article" >:: test_valid_article;
         "invalid pagination" >:: test_invalid_pagination;
         "domain parsing" >:: test_domain_parsing;
         "todo request validation" >:: test_todo_request_validation
       ]

let () = run_test_tt_main suite

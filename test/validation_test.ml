let messages = function
  | Ok _ -> []
  | Error errors ->
      List.map
        (fun ({ Validation.field; message } : Validation.error) -> field, message)
        errors

let () =
  let registration_errors =
    Realworld_user_validation.registration ~email:"not-an-email" ~username:"  "
      ~password:"short"
    |> messages
  in
  assert (List.length registration_errors = 3);
  assert (List.mem ("username", "can't be blank") registration_errors);
  assert
    (List.mem
       ("password", "is too short (minimum is 8 characters)")
       registration_errors);

  let registration =
    Realworld_user_validation.registration ~email:"  user@example.com "
      ~username:" alice " ~password:"password123"
  in
  (match registration with
   | Error _ -> assert false
   | Ok command ->
       assert (Email.to_string command.email = "user@example.com");
       assert (Username.to_string command.username = "alice");
       assert (command.password = "password123"));

  assert
    (messages
       (Realworld_user_validation.update ~email:None ~username:None
          ~password:None ~bio:None ~image:None)
     = [ "user", "must contain at least one field" ]);

  (match
     Realworld_article_validation.create ~title:"  A title "
       ~description:" description " ~body:" body "
       ~tag_list:[ " ocaml "; "api"; "ocaml" ]
   with
   | Error _ -> assert false
   | Ok (Realworld_article_validation.Create article) ->
       assert (article.title = "A title");
       assert (article.tag_list = [ "api"; "ocaml" ]));

  assert
    (messages (Realworld_article_validation.pagination ~limit:(Some "101") ~offset:(Some "-1"))
     = [ "limit", "is invalid"; "offset", "is invalid" ])

let () =
  assert (Email.parse "invalid" = Error "is invalid");
  assert (Username.parse "   " = Error "can't be blank");
  assert (Slug.to_string (Slug.of_title "Hello, Typed World!") = "hello-typed-world")

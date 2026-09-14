open OUnit2

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

let test_schema_derivation _ =
  let required = assoc "required" Todo_dto.create_request_openapi_schema in
  assert_equal (`List [ `String "title" ]) required;
  let properties = assoc "properties" Todo_dto.create_request_openapi_schema in
  ignore (assoc "title" properties);
  ignore (assoc "completed" properties);
  ignore (assoc "order" properties)

let test_nested_realworld_schema_derivation _ =
  let article =
    Realworld_article_dto.response_openapi_schema |> assoc "properties"
    |> assoc "article"
  in
  let properties = assoc "properties" article in
  ignore (assoc "author" properties);
  ignore (assoc "tagList" properties);
  let create_article =
    Realworld_article_dto.create_request_openapi_schema |> assoc "properties"
    |> assoc "article"
  in
  assert_equal
    (`List [ `String "title"; `String "description"; `String "body" ])
    (assoc "required" create_article)

let unavailable () =
  Lwt.return
    (Error
       (App_error.infrastructure_failure ~component:"test" ~operation:"unused"
          ~kind:App_error.Unavailable ~diagnostic:"unused"))

let realworld_endpoints () =
  let users : Realworld_user_port.t =
    {
      create = (fun ~email:_ ~username:_ ~password_hash:_ -> unavailable ());
      by_email = (fun _ -> unavailable ());
      by_id = (fun _ -> unavailable ());
      update = (fun _ _ -> unavailable ());
    }
  in
  let profiles : Realworld_profile_port.t =
    {
      get = (fun ~viewer_id:_ _ -> unavailable ());
      follow = (fun ~follower_id:_ _ -> unavailable ());
      unfollow = (fun ~follower_id:_ _ -> unavailable ());
    }
  in
  let articles : Realworld_article_port.t =
    {
      create = (fun ~author_id:_ ~slug:_ _ -> unavailable ());
      get = (fun ~viewer_id:_ _ -> unavailable ());
      list = (fun ~viewer_id:_ _ -> unavailable ());
      feed = (fun ~viewer_id:_ _pagination -> unavailable ());
      update = (fun ~author_id:_ ~slug:_ ~new_slug:_ _ -> unavailable ());
      delete = (fun ~author_id:_ ~slug:_ -> unavailable ());
      favorite = (fun ~user_id:_ ~slug:_ -> unavailable ());
      unfavorite = (fun ~user_id:_ ~slug:_ -> unavailable ());
    }
  in
  let comments : Realworld_comment_port.t =
    {
      create = (fun ~author_id:_ ~slug:_ ~body:_ -> unavailable ());
      get = (fun ~viewer_id:_ _ -> unavailable ());
      list = (fun ~viewer_id:_ ~slug:_ -> unavailable ());
      delete = (fun ~author_id:_ ~id:_ -> unavailable ());
    }
  in
  let tags : Realworld_tag_port.t = { list = unavailable } in
  let tokens = Token_service.create ~issue:(fun _ -> "token") ~verify:(fun _ -> None) in
  let password_hasher =
    Password_hasher.create
      ~hash:(fun password -> New_password.to_string password |> Password_hash.of_string)
      ~verify:(fun ~password encoded ->
        String.equal (Password.to_string password) (Password_hash.to_string encoded))
  in
  let user_service =
    Realworld_user_service.create ~tokens ~password_hasher ~users ~profiles
  in
  let profile_service = Realworld_profile_service.create profiles in
  let article_service =
    Realworld_article_service.create
      ~randomness:
        (Runtime.Randomness.create ~bytes:(fun count -> String.make count '\000'))
      articles
  in
  let comment_service =
    Realworld_comment_service.create ~find_article:articles.get ~comments
  in
  let tag_service = Realworld_tag_service.create tags in
  Realworld_controller.endpoints ~users:user_service ~profiles:profile_service
    ~articles:article_service ~comments:comment_service ~tags:tag_service

let test_realworld_documentation _ =
  let document =
    realworld_endpoints () |> Endpoint.contracts |> Openapi_document.json
  in
  let paths = assoc "paths" document in
  let expected =
    [
      "/api/users/login";
      "/api/users";
      "/api/user";
      "/api/profiles/{username}";
      "/api/profiles/{username}/follow";
      "/api/articles";
      "/api/articles/feed";
      "/api/articles/{slug}";
      "/api/articles/{slug}/favorite";
      "/api/articles/{slug}/comments";
      "/api/articles/{slug}/comments/{id}";
      "/api/tags";
    ]
  in
  List.iter (fun path -> ignore (assoc path paths)) expected;
  let create_article = paths |> assoc "/api/articles" |> assoc "post" in
  ignore (assoc "requestBody" create_article);
  ignore (assoc "security" create_article);
  ignore (create_article |> assoc "responses" |> assoc "422");
  let list_articles = paths |> assoc "/api/articles" |> assoc "get" in
  assert_equal 5
    (list_articles |> assoc "parameters" |> Yojson.Safe.Util.to_list |> List.length)

let response_statuses operation =
  match assoc "responses" operation with
  | `Assoc responses -> List.map fst responses
  | _ -> assert_failure "responses is not an object"

let count status statuses = List.length (List.filter (String.equal status) statuses)

(* The default policy documents every status the shared error policy can answer with,
   in the framework's error body; public endpoints omit 401 and 403. *)
let test_default_error_catalogue _ =
  let service =
    Todo_service.create
      {
        list = unavailable;
        find = (fun _ -> unavailable ());
        create = (fun _ -> unavailable ());
        patch = (fun _ _ -> unavailable ());
        delete = (fun _ -> unavailable ());
        delete_all = unavailable;
      }
  in
  let document =
    Todo_controller.endpoints ~service ~public_todos_url:"http://localhost/todos"
    |> Endpoint.contracts |> Openapi_document.json
  in
  let paths = assoc "paths" document in
  let get_todo = paths |> assoc "/todos/{id}" |> assoc "get" |> response_statuses in
  assert_equal ~printer:(String.concat ",")
    [ "200"; "404"; "409"; "422"; "500"; "503" ]
    get_todo;
  let create_todo = paths |> assoc "/todos" |> assoc "post" |> response_statuses in
  assert_equal ~printer:(String.concat ",")
    [ "201"; "404"; "409"; "422"; "500"; "503"; "400"; "413"; "415" ]
    create_todo;
  (* The created todo's location is a derived response header, documented on 201. *)
  ignore
    (paths |> assoc "/todos" |> assoc "post" |> assoc "responses" |> assoc "201"
    |> assoc "headers" |> assoc "Location");
  let schemas = document |> assoc "components" |> assoc "schemas" in
  ignore (assoc "ErrorMessage" schemas)

(* RealWorld answers malformed JSON with 422, which the application catalogue already
   documents, so the request-error catalogue adds no 400 and no second 422. *)
let test_realworld_request_errors_deduplicated _ =
  let document =
    realworld_endpoints () |> Endpoint.contracts |> Openapi_document.json
  in
  let statuses =
    document |> assoc "paths" |> assoc "/api/articles" |> assoc "post"
    |> response_statuses
  in
  assert_equal ~printer:string_of_int 1 (count "422" statuses);
  assert_equal ~printer:string_of_int 0 (count "400" statuses);
  assert_equal ~printer:string_of_int 1 (count "413" statuses)

let test_realworld_components _ =
  let document =
    realworld_endpoints () |> Endpoint.contracts |> Openapi_document.json
  in
  let schemas = document |> assoc "components" |> assoc "schemas" in
  ignore (assoc "Article" schemas);
  ignore (assoc "Profile" schemas);
  ignore (assoc "ErrorResponse" schemas);
  let response_schema =
    document |> assoc "paths" |> assoc "/api/articles/{slug}" |> assoc "get"
    |> assoc "responses" |> assoc "200" |> assoc "content" |> assoc "application/json"
    |> assoc "schema"
  in
  assert_equal (`String "#/components/schemas/ArticleResponse")
    (assoc "$ref" response_schema)

let suite =
  "application openapi"
  >::: [
         "derived schema" >:: test_schema_derivation;
         "nested RealWorld schema" >:: test_nested_realworld_schema_derivation;
         "RealWorld API documentation" >:: test_realworld_documentation;
         "RealWorld components" >:: test_realworld_components;
         "default error catalogue" >:: test_default_error_catalogue;
         "RealWorld request errors deduplicated"
         >:: test_realworld_request_errors_deduplicated;
       ]

let () = run_test_tt_main suite

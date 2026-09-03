open OUnit2

let json_body ~schema decode = Api_codec.Request.identity ~schema ~decode

let json_response ?status ~description ~schema encode =
  Endpoint.json_response ?status ~description (Api_codec.Response.make ~schema ~encode)

let empty_response =
  json_response ~description:"Test response" ~schema:(`Assoc []) (fun () -> `Null)

let get route =
  Endpoint.Json.get route ~operation_id:"testOperation" ~summary:"Test operation"
    ~auth:Authentication.public ~request:Endpoint.no_request ~response:empty_response

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

let test_path_and_method _ =
  let id = Route.param ~name:"id" Parameter.Codec.int64 in
  let document =
    [ get Route.(root / "todos" /: id) (fun _id _context -> Lwt_result.return ()) ]
    |> Endpoint.contracts |> Openapi_document.json
  in
  let paths = assoc "paths" document in
  let item = assoc "/todos/{id}" paths in
  let operation = assoc "get" item in
  match assoc "parameters" operation with
  | `List [ parameter ] ->
      assert_equal (`String "id") (assoc "name" parameter);
      assert_equal (`String "path") (assoc "in" parameter)
  | _ -> assert_failure "expected one path parameter"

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

let test_request_body _ =
  let body =
    json_body ~schema:Todo_dto.create_request_openapi_schema
      Todo_dto.create_request_of_yojson
  in
  let document =
    [
      Endpoint.Json.post
        Route.(root / "todos")
        (fun _context -> Lwt_result.return ())
        ~operation_id:"testOperation" ~summary:"Test operation"
        ~auth:Authentication.public ~request:Endpoint.no_request ~body
        ~response:empty_response;
    ]
    |> Endpoint.contracts |> Openapi_document.json
  in
  let operation = document |> assoc "paths" |> assoc "/todos" |> assoc "post" in
  ignore (assoc "requestBody" operation)

let test_servers _ =
  let document =
    Openapi_document.json
      ~servers:[ "https://api.example.test" ]
      (Endpoint.contracts
         [ get Route.(root / "health") (fun _context -> Lwt_result.return ()) ])
  in
  assert_equal
    (`List [ `Assoc [ ("url", `String "https://api.example.test") ] ])
    (assoc "servers" document)

let test_typed_json_endpoint _ =
  let decode = function
    | `Assoc fields -> (
        match List.assoc_opt "value" fields with
        | Some (`Int value) -> Ok value
        | _ -> Error "value must be an integer")
    | _ -> Error "expected an object"
  in
  let body = json_body ~schema:(`Assoc [ ("type", `String "object") ]) decode in
  let response =
    json_response ~status:`Created ~description:"Doubled"
      ~schema:(`Assoc [ ("type", `String "object") ])
      (fun value -> `Assoc [ ("doubled", `Int value) ])
  in
  let endpoint =
    Endpoint.Json.post
      Route.(root / "double")
      ~summary:"Double" ~operation_id:"double" ~body ~auth:Authentication.public
      ~request:Endpoint.no_request ~response
      (fun context -> Lwt.return (Ok (Handler_context.body context * 2)))
  in
  let http_response =
    Dream.request ~headers:[ ("Content-Type", "application/json") ] {|{"value":3}|}
    |> Endpoint.handler endpoint |> Lwt_main.run
  in
  assert_equal `Created (Dream.status http_response);
  assert_equal {|{"doubled":6}|} (Lwt_main.run (Dream.body http_response));
  let operation =
    Openapi_document.json [ Endpoint.contract endpoint ]
    |> assoc "paths" |> assoc "/double" |> assoc "post"
  in
  ignore (assoc "requestBody" operation);
  let responses = assoc "responses" operation in
  ignore (assoc "201" responses);
  ignore (assoc "413" responses);
  ignore (assoc "415" responses)

let test_validated_json_endpoint _ =
  let decode = function
    | `Assoc fields -> (
        match List.assoc_opt "name" fields with
        | Some (`String value) -> Ok value
        | _ -> Error "name must be a string")
    | _ -> Error "expected an object"
  in
  let validate value =
    Validation.string ~field:"name"
      [ ((fun name -> name <> ""), "can't be blank") ]
      value
  in
  let body =
    Api_codec.Request.make
      ~schema:(`Assoc [ ("type", `String "object") ])
      ~validate ~decode
  in
  let response =
    json_response ~description:"Name"
      ~schema:(`Assoc [ ("type", `String "string") ])
      (fun value -> `String value)
  in
  let endpoint =
    Endpoint.Json.post
      Route.(root / "names")
      ~summary:"Name" ~operation_id:"name" ~body ~auth:Authentication.public
      ~request:Endpoint.no_request ~response
      (fun context -> Lwt.return (Ok (Handler_context.body context)))
  in
  let run body =
    Dream.request ~headers:[ ("Content-Type", "application/json") ] body
    |> Endpoint.handler endpoint |> Lwt_main.run
  in
  let malformed = run {|{"name":1}|} in
  assert_equal `Bad_Request (Dream.status malformed);
  let invalid = run {|{"name":"   "}|} in
  assert_equal 422 (Dream.status invalid |> Dream.status_to_int);
  let valid = run {|{"name":" Alice "}|} in
  assert_equal `OK (Dream.status valid);
  assert_equal {|"Alice"|} (Lwt_main.run (Dream.body valid))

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
  let service : Todo_service.t =
    {
      list = unavailable;
      get = (fun _ -> unavailable ());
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
  "openapi"
  >::: [
         "path and method" >:: test_path_and_method;
         "derived schema" >:: test_schema_derivation;
         "nested RealWorld schema" >:: test_nested_realworld_schema_derivation;
         "request body" >:: test_request_body;
         "servers" >:: test_servers;
         "typed JSON endpoint" >:: test_typed_json_endpoint;
         "validated JSON endpoint" >:: test_validated_json_endpoint;
         "RealWorld API documentation" >:: test_realworld_documentation;
         "RealWorld components" >:: test_realworld_components;
         "default error catalogue" >:: test_default_error_catalogue;
         "RealWorld request errors deduplicated"
         >:: test_realworld_request_errors_deduplicated;
       ]

let () = run_test_tt_main suite

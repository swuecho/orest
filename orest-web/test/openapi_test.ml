open OUnit2

let json_body ~schema ~encode decode =
  Api_codec.Request.make ~validate:Validation.valid ~schema ~decode ~encode

(* A test client reads the raw JSON, so the wire type is the JSON itself. *)
let json_response ?status ?headers ~description ~schema encode =
  Response.json ?status ?headers ~description
    (Api_codec.Response.contramap encode
       (Api_codec.Response.make ~encode:Fun.id ~decode:Result.ok ~schema))

let empty_response =
  json_response ~description:"Test response" ~schema:(`Assoc []) (fun () -> `Null)

let get ?policy route handler =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ?policy ~security:Authentication.Security.public
       ~operation_id:"testOperation" ~summary:"Test operation" ~response:empty_response
       route)
    handler

let object_schema = `Assoc [ ("type", `String "object") ]

let name_of_yojson = function
  | `Assoc fields -> (
      match List.assoc_opt "name" fields with
      | Some (`String value) -> Ok value
      | _ -> Error "name must be a string")
  | _ -> Error "expected an object"

let name_to_yojson name = `Assoc [ ("name", `String name) ]

let post ?policy ~operation_id route =
  Endpoint.implement ~auth:Authentication.public
    (Spec.post ?policy ~operation_id ~summary:"Test operation"
       ~body:(json_body ~schema:object_schema ~encode:name_to_yojson name_of_yojson)
       ~response:
         (json_response ~status:`Created ~description:"Created"
            ~schema:(`Assoc [ ("type", `String "string") ])
            (fun name -> `String name))
       ~security:Authentication.Security.public route)
    (fun _ body -> Lwt_result.return body)

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

let response_statuses operation =
  match assoc "responses" operation with
  | `Assoc responses -> List.map fst responses
  | _ -> assert_failure "responses is not an object"

let count status statuses = List.length (List.filter (String.equal status) statuses)

let test_path_and_method _ =
  let id = Route.param ~name:"id" Scalar_codec.int64 in
  let document =
    [ get Route.(root / "items" /: id) (fun _id _ () -> Lwt_result.return ()) ]
    |> Endpoint.contracts |> Openapi_document.json
  in
  let paths = assoc "paths" document in
  let item = assoc "/items/{id}" paths in
  let operation = assoc "get" item in
  match assoc "parameters" operation with
  | `List [ parameter ] ->
      assert_equal (`String "id") (assoc "name" parameter);
      assert_equal (`String "path") (assoc "in" parameter)
  | _ -> assert_failure "expected one path parameter"

let test_request_body _ =
  let document =
    [ post ~operation_id:"create" Route.(root / "items") ]
    |> Endpoint.contracts |> Openapi_document.json
  in
  let operation = document |> assoc "paths" |> assoc "/items" |> assoc "post" in
  let body = assoc "requestBody" operation in
  assert_equal (`Bool true) (assoc "required" body);
  ignore (body |> assoc "content" |> assoc "application/json" |> assoc "schema")

let test_servers_and_title _ =
  let document =
    Openapi_document.json ~title:"Test API"
      ~servers:[ "https://api.example.test" ]
      (Endpoint.contracts
         [ get Route.(root / "health") (fun _ () -> Lwt_result.return ()) ])
  in
  assert_equal
    (`List [ `Assoc [ ("url", `String "https://api.example.test") ] ])
    (assoc "servers" document);
  assert_equal (`String "Test API") (document |> assoc "info" |> assoc "title")

let operation path method_ document =
  document |> assoc "paths" |> assoc path |> assoc method_

let test_operation_description_and_deprecated _ =
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Summary" ~description:"A longer description" ~deprecated:true
         ~operation_id:"described" ~response:empty_response
         ~security:Authentication.Security.public
         Route.(root / "items"))
      (fun _ () -> Lwt_result.return ())
  in
  let operation =
    operation "/items" "get" (Openapi_document.json [ Endpoint.contract endpoint ])
  in
  assert_equal (`String "A longer description") (assoc "description" operation);
  assert_equal (`Bool true) (assoc "deprecated" operation)

let test_response_headers _ =
  let headers =
    [
      Response.header ~name:"X-Total" ~description:"Total count"
        ~schema:(`Assoc [ ("type", `String "integer") ])
        ~value:(fun _ -> "0")
        ();
    ]
  in
  let response =
    json_response ~headers ~description:"Items" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Items" ~operation_id:"items" ~response
         ~security:Authentication.Security.public
         Route.(root / "items"))
      (fun _ () -> Lwt_result.return ())
  in
  let header =
    Openapi_document.json [ Endpoint.contract endpoint ]
    |> operation "/items" "get" |> assoc "responses" |> assoc "200" |> assoc "headers"
    |> assoc "X-Total"
  in
  assert_equal (`String "Total count") (assoc "description" header);
  assert_equal (`Assoc [ ("type", `String "integer") ]) (assoc "schema" header)

let test_optional_request_body _ =
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.patch ~summary:"Patch" ~operation_id:"patchItems"
         ~body:
           (Api_codec.Request.optional
              (json_body ~schema:object_schema ~encode:name_to_yojson name_of_yojson))
         ~response:empty_response ~security:Authentication.Security.public
         Route.(root / "items"))
      (fun _ _ -> Lwt_result.return ())
  in
  let body =
    Openapi_document.json [ Endpoint.contract endpoint ]
    |> operation "/items" "patch" |> assoc "requestBody"
  in
  assert_equal (`Bool false) (assoc "required" body)

let test_typed_json_endpoint _ =
  let decode = function
    | `Assoc fields -> (
        match List.assoc_opt "value" fields with
        | Some (`Int value) -> Ok value
        | _ -> Error "value must be an integer")
    | _ -> Error "expected an object"
  in
  let body =
    json_body ~schema:object_schema
      ~encode:(fun value -> `Assoc [ ("value", `Int value) ])
      decode
  in
  let response =
    json_response ~status:`Created ~description:"Doubled" ~schema:object_schema
      (fun value -> `Assoc [ ("doubled", `Int value) ])
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"Double" ~operation_id:"double" ~body ~response
         ~security:Authentication.Security.public
         Route.(root / "double"))
      (fun _ body -> Lwt.return (Ok (body * 2)))
  in
  let http_response =
    Dream.request ~headers:[ ("Content-Type", "application/json") ] {|{"value":3}|}
    |> Dream_adapter.handler endpoint
    |> Lwt_main.run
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
  let validate value =
    Validation.string ~field:"name"
      [ ((fun name -> name <> ""), "can't be blank") ]
      value
  in
  let body =
    Api_codec.Request.make ~schema:object_schema ~validate ~decode:name_of_yojson
      ~encode:name_to_yojson
  in
  let response =
    json_response ~description:"Name"
      ~schema:(`Assoc [ ("type", `String "string") ])
      (fun value -> `String value)
  in
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.post ~summary:"Name" ~operation_id:"name" ~body ~response
         ~security:Authentication.Security.public
         Route.(root / "names"))
      (fun _ body -> Lwt.return (Ok body))
  in
  let run body =
    Dream.request ~headers:[ ("Content-Type", "application/json") ] body
    |> Dream_adapter.handler endpoint
    |> Lwt_main.run
  in
  let malformed = run {|{"name":1}|} in
  assert_equal `Bad_Request (Dream.status malformed);
  let invalid = run {|{"name":"   "}|} in
  assert_equal 422 (Dream.status invalid |> Dream.status_to_int);
  let valid = run {|{"name":" Alice "}|} in
  assert_equal `OK (Dream.status valid);
  assert_equal {|"Alice"|} (Lwt_main.run (Dream.body valid))

(* The default policy documents every status the shared error policy can answer with,
   in the framework's error body; public endpoints omit 401 and 403, and request errors
   are documented only where a body is read. *)
let test_default_error_catalogue _ =
  let id = Route.param ~name:"id" Scalar_codec.int64 in
  let document =
    [
      get Route.(root / "items" /: id) (fun _id _ () -> Lwt_result.return ());
      post ~operation_id:"create" Route.(root / "items");
    ]
    |> Endpoint.contracts |> Openapi_document.json
  in
  let paths = assoc "paths" document in
  assert_equal ~printer:(String.concat ",")
    [ "200"; "404"; "409"; "422"; "500"; "503" ]
    (paths |> assoc "/items/{id}" |> assoc "get" |> response_statuses);
  assert_equal ~printer:(String.concat ",")
    [ "201"; "404"; "409"; "422"; "500"; "503"; "400"; "413"; "415" ]
    (paths |> assoc "/items" |> assoc "post" |> response_statuses);
  ignore (document |> assoc "components" |> assoc "schemas" |> assoc "ErrorMessage")

(* A policy that answers malformed JSON with 422 shares that status with the
   application catalogue, so it is documented once and no 400 appears. *)
let test_request_error_statuses_are_documented_once _ =
  let status = function
    | Request_error.Malformed_body _ -> Error_policy.unprocessable_entity
    | error -> Error_policy.status_of_request_error error
  in
  let policy = Error_policy.make ~request_error_status:status () in
  let statuses =
    [ post ~policy ~operation_id:"create" Route.(root / "items") ]
    |> Endpoint.contracts |> Openapi_document.json |> assoc "paths" |> assoc "/items"
    |> assoc "post" |> response_statuses
  in
  assert_equal ~printer:string_of_int 1 (count "422" statuses);
  assert_equal ~printer:string_of_int 0 (count "400" statuses);
  assert_equal ~printer:string_of_int 1 (count "413" statuses)

(* Security schemes are derived from the endpoints' authentication policies: one entry
   per distinct scheme, named and described from the scheme unless overridden. *)
let test_security_schemes_are_derived _ =
  let authenticate credential = Lwt_result.return credential in
  let token = Authentication.scheme ~scheme:"Token" authenticate in
  let bearer =
    Authentication.bearer ~name:"BearerAuth" ~description:"A bearer token" authenticate
  in
  let secured ~auth ~operation_id route =
    Endpoint.implement ~auth
      (Spec.get ~summary:"Test" ~operation_id ~response:empty_response
         ~security:(Authentication.security auth)
         route)
      (fun _ () -> Lwt_result.return ())
  in
  let document =
    [
      secured ~auth:token.required ~operation_id:"a" Route.(root / "a");
      secured ~auth:bearer.optional ~operation_id:"b" Route.(root / "b");
      get Route.(root / "c") (fun _ () -> Lwt_result.return ());
    ]
    |> Endpoint.contracts |> Openapi_document.json
  in
  let schemes = document |> assoc "components" |> assoc "securitySchemes" in
  (match schemes with
  | `Assoc entries -> assert_equal [ "BearerAuth"; "TokenAuth" ] (List.map fst entries)
  | _ -> assert_failure "securitySchemes is not an object");
  assert_equal (`String "http") (schemes |> assoc "BearerAuth" |> assoc "type");
  assert_equal (`String "bearer") (schemes |> assoc "BearerAuth" |> assoc "scheme");
  assert_equal (`String "A bearer token")
    (schemes |> assoc "BearerAuth" |> assoc "description");
  assert_equal (`String "apiKey") (schemes |> assoc "TokenAuth" |> assoc "type");
  assert_equal (`String "Authorization") (schemes |> assoc "TokenAuth" |> assoc "name");
  assert_equal (`String "Use the complete value: Token <credential>")
    (schemes |> assoc "TokenAuth" |> assoc "description");
  let operation_security path =
    document |> assoc "paths" |> assoc path |> assoc "get" |> assoc "security"
  in
  assert_equal (`List [ `Assoc [ ("TokenAuth", `List []) ] ]) (operation_security "/a");
  assert_equal
    (`List [ `Assoc [ ("BearerAuth", `List []) ]; `Assoc [] ])
    (operation_security "/b");
  let public_only =
    [ get Route.(root / "c") (fun _ () -> Lwt_result.return ()) ]
    |> Endpoint.contracts |> Openapi_document.json
  in
  assert_equal (`Assoc []) (public_only |> assoc "components" |> assoc "securitySchemes")

let test_explicit_error_responses_kept_on_public_route _ =
  let error_responses =
    Error_policy.error_responses (Error_policy.make ())
    |> List.filter (fun (r : Response.t) -> not (String.equal r.status "403"))
  in
  let policy = Error_policy.make ~error_responses () in
  let statuses =
    [ post ~policy ~operation_id:"login" Route.(root / "login") ]
    |> Endpoint.contracts |> Openapi_document.json |> assoc "paths" |> assoc "/login"
    |> assoc "post" |> response_statuses
  in
  assert_equal ~printer:string_of_int 1 (count "401" statuses);
  assert_equal ~printer:string_of_int 0 (count "403" statuses)

let test_generated_document_is_structurally_valid _ =
  let document =
    [
      get Route.(root / "items") (fun _ () -> Lwt_result.return ());
      post ~operation_id:"create" Route.(root / "items");
    ]
    |> Endpoint.contracts |> Openapi_document.json
  in
  Openapi_assert.validate document

let suite =
  "openapi"
  >::: [
         "path and method" >:: test_path_and_method;
         "request body" >:: test_request_body;
         "servers and title" >:: test_servers_and_title;
         "operation description and deprecated"
         >:: test_operation_description_and_deprecated;
         "response headers" >:: test_response_headers;
         "optional request body" >:: test_optional_request_body;
         "typed JSON endpoint" >:: test_typed_json_endpoint;
         "validated JSON endpoint" >:: test_validated_json_endpoint;
         "default error catalogue" >:: test_default_error_catalogue;
         "request error statuses are documented once"
         >:: test_request_error_statuses_are_documented_once;
         "security schemes are derived" >:: test_security_schemes_are_derived;
         "explicit error responses kept on public route"
         >:: test_explicit_error_responses_kept_on_public_route;
         "generated document is structurally valid"
         >:: test_generated_document_is_structurally_valid;
       ]

let () = run_test_tt_main suite

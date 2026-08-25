open OUnit2

let dummy _request = Dream.empty `No_Content

let endpoint ?request_schema ?(parameters = []) ~meth path =
  Endpoint.make ~meth ~operation_id:"testOperation" ~summary:"Test operation"
    ?request_schema ~parameters path dummy

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

let test_path_and_method _ =
  let document =
    [ endpoint ~meth:`GET "/todos/:id" ] |> Endpoint.openapi_json
  in
  let paths = assoc "paths" document in
  let item = assoc "/todos/{id}" paths in
  ignore (assoc "get" item)

let test_schema_derivation _ =
  let required = assoc "required" Todo_dto.create_request_openapi_schema in
  assert_equal (`List [ `String "title" ]) required;
  let properties = assoc "properties" Todo_dto.create_request_openapi_schema in
  ignore (assoc "title" properties);
  ignore (assoc "completed" properties);
  ignore (assoc "order" properties)

let test_request_body _ =
  let document =
    [ endpoint ~meth:`POST "/todos"
        ~request_schema:Todo_dto.create_request_openapi_schema ]
    |> Endpoint.openapi_json
  in
  let operation = document |> assoc "paths" |> assoc "/todos" |> assoc "post" in
  ignore (assoc "requestBody" operation)

let suite =
  "openapi"
  >::: [ "path and method" >:: test_path_and_method;
         "derived schema" >:: test_schema_derivation;
         "request body" >:: test_request_body ]

let () = run_test_tt_main suite

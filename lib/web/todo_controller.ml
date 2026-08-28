let id_request =
  Request_decoder.path ~name:"id" ~schema:Endpoint.integer_schema
    ~description:"Todo identifier" Request_decoder.int64

let endpoints ~(service : Todo_service.t) ~public_todos_url =
  let response_json = Todo_dto.response_json ~public_todos_url in
  let get_one () id _request = service.get id in
  let create () () command _request = service.create command in
  let patch () id command _request = service.patch id command in
  let delete_one () id _request = service.delete id in

  let response_schema = Todo_dto.response_openapi_schema in
  let todo_response ?status description =
    Endpoint.json_response ?status ~description ~schema:response_schema response_json
  in
  let todo_body =
    Endpoint.validated_json_body ~schema:Todo_dto.create_request_openapi_schema
      ~validate:Todo_dto.validate_create Todo_dto.create_request_of_yojson
  in
  let patch_body =
    Endpoint.validated_json_body ~schema:Todo_dto.patch_request_openapi_schema
      ~validate:Todo_dto.validate_patch Todo_dto.patch_request_of_yojson
  in
  [
    Endpoint.Json.get "/todos"
      (fun () () _request -> service.list ())
      ~auth:Realworld_auth.public ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Todos"
           ~schema:(`Assoc [ ("type", `String "array"); ("items", response_schema) ])
           (fun todos -> `List (List.map response_json todos)))
      ~tags:[ "Todos" ] ~summary:"List todos" ~operation_id:"listTodos";
    Endpoint.Json.post "/todos" create ~auth:Realworld_auth.public
      ~request:Endpoint.no_request ~tags:[ "Todos" ] ~summary:"Create a todo"
      ~operation_id:"createTodo" ~body:todo_body
      ~response:(todo_response ~status:`Created "Todo created");
    Endpoint.No_content.delete "/todos"
      (fun () () _request -> service.delete_all ())
      ~auth:Realworld_auth.public ~request:Endpoint.no_request ~tags:[ "Todos" ]
      ~summary:"Delete all todos" ~operation_id:"deleteAllTodos";
    Endpoint.Json.get "/todos/:id" get_one ~auth:Realworld_auth.public ~tags:[ "Todos" ]
      ~summary:"Get a todo" ~operation_id:"getTodo" ~request:id_request
      ~response:(todo_response "Todo");
    Endpoint.Json.patch "/todos/:id" patch ~auth:Realworld_auth.public ~tags:[ "Todos" ]
      ~summary:"Update a todo" ~operation_id:"updateTodo" ~request:id_request
      ~body:patch_body
      ~response:(todo_response "Todo updated");
    Endpoint.No_content.delete "/todos/:id" delete_one ~auth:Realworld_auth.public
      ~tags:[ "Todos" ] ~summary:"Delete a todo" ~operation_id:"deleteTodo"
      ~request:id_request;
  ]

let routes ~service ~public_todos_url =
  endpoints ~service ~public_todos_url |> Endpoint.dream_routes

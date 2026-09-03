let id_request =
  Parameter.path ~name:"id" ~description:"Todo identifier" Parameter.Codec.int64
  |> Request_decoder.parameter

let endpoints ~(service : Todo_service.t) ~public_todos_url =
  let response_json = Todo_dto.response_json ~public_todos_url in
  let get_one context = service.get (Handler_context.params context) in
  let create context = service.create (Handler_context.body context) in
  let patch context =
    service.patch (Handler_context.params context) (Handler_context.body context)
  in
  let delete_one context = service.delete (Handler_context.params context) in

  let response_schema = Todo_dto.response_openapi_schema in
  let response_codec =
    Api_codec.Response.make ~schema:response_schema ~encode:response_json
  in
  let todo_response ?status description =
    Endpoint.json_response ?status ~description response_codec
  in
  let todo_body =
    Api_codec.Request.make ~schema:Todo_dto.create_request_openapi_schema
      ~validate:Todo_dto.validate_create ~decode:Todo_dto.create_request_of_yojson
  in
  let patch_body =
    Api_codec.Request.make ~schema:Todo_dto.patch_request_openapi_schema
      ~validate:Todo_dto.validate_patch ~decode:Todo_dto.patch_request_of_yojson
  in
  [
    Endpoint.Json.get "/todos"
      (fun _context -> service.list ())
      ~auth:Authentication.public ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Todos"
           (Api_codec.Response.list response_codec))
      ~tags:[ "Todos" ] ~summary:"List todos" ~operation_id:"listTodos";
    Endpoint.Json.post "/todos" create ~auth:Authentication.public
      ~request:Endpoint.no_request ~tags:[ "Todos" ] ~summary:"Create a todo"
      ~operation_id:"createTodo" ~body:todo_body
      ~response:(todo_response ~status:`Created "Todo created");
    Endpoint.No_content.delete "/todos"
      (fun _context -> service.delete_all ())
      ~auth:Authentication.public ~request:Endpoint.no_request ~tags:[ "Todos" ]
      ~summary:"Delete all todos" ~operation_id:"deleteAllTodos";
    Endpoint.Json.get "/todos/:id" get_one ~auth:Authentication.public ~tags:[ "Todos" ]
      ~summary:"Get a todo" ~operation_id:"getTodo" ~request:id_request
      ~response:(todo_response "Todo");
    Endpoint.Json.patch "/todos/:id" patch ~auth:Authentication.public ~tags:[ "Todos" ]
      ~summary:"Update a todo" ~operation_id:"updateTodo" ~request:id_request
      ~body:patch_body
      ~response:(todo_response "Todo updated");
    Endpoint.No_content.delete "/todos/:id" delete_one ~auth:Authentication.public
      ~tags:[ "Todos" ] ~summary:"Delete a todo" ~operation_id:"deleteTodo"
      ~request:id_request;
  ]

let routes ~service ~public_todos_url =
  endpoints ~service ~public_todos_url |> Endpoint.dream_routes

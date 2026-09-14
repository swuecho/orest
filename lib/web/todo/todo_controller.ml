let id = Route.param ~name:"id" ~description:"Todo identifier" Parameter.Codec.int64

let endpoints ~(service : Todo_service.t) ~public_todos_url =
  let response_json = Todo_dto.response_json ~public_todos_url in
  let get_one id _context = service.get id in
  let create context = service.create (Handler_context.body context) in
  let patch id context = service.patch id (Handler_context.body context) in
  let delete_one id _context = service.delete id in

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
    Endpoint.Json.get
      Route.(root / "todos")
      (fun _context -> service.list ())
      ~auth:Authentication.public ~request:Endpoint.no_request
      ~response:
        (Endpoint.json_response ~description:"Todos"
           (Api_codec.Response.list response_codec))
      ~tags:[ "Todos" ] ~summary:"List todos" ~operation_id:"listTodos";
    Endpoint.Json.post
      Route.(root / "todos")
      create ~auth:Authentication.public ~request:Endpoint.no_request ~tags:[ "Todos" ]
      ~summary:"Create a todo" ~operation_id:"createTodo" ~body:todo_body
      ~response:
        (Endpoint.json_response ~status:`Created
           ~headers:
             [
               Endpoint.derived_response_header ~name:"Location"
                 ~description:"URL of the created todo"
                 ~value:(fun (todo : Todo.t) ->
                   Printf.sprintf "%s/%Ld" public_todos_url todo.id)
                 ();
             ]
           ~description:"Todo created" response_codec);
    Endpoint.No_content.delete
      Route.(root / "todos")
      (fun _context -> service.delete_all ())
      ~auth:Authentication.public ~request:Endpoint.no_request ~tags:[ "Todos" ]
      ~summary:"Delete all todos" ~operation_id:"deleteAllTodos";
    Endpoint.Json.get
      Route.(root / "todos" /: id)
      get_one ~auth:Authentication.public ~tags:[ "Todos" ] ~summary:"Get a todo"
      ~operation_id:"getTodo" ~request:Endpoint.no_request
      ~response:(todo_response "Todo");
    Endpoint.Json.patch
      Route.(root / "todos" /: id)
      patch ~auth:Authentication.public ~tags:[ "Todos" ] ~summary:"Update a todo"
      ~operation_id:"updateTodo" ~request:Endpoint.no_request ~body:patch_body
      ~response:(todo_response "Todo updated");
    Endpoint.No_content.delete
      Route.(root / "todos" /: id)
      delete_one ~auth:Authentication.public ~tags:[ "Todos" ] ~summary:"Delete a todo"
      ~operation_id:"deleteTodo" ~request:Endpoint.no_request;
  ]

let routes ~service ~public_todos_url =
  endpoints ~service ~public_todos_url |> Endpoint.dream_routes

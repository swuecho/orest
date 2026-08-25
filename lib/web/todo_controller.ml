open Lwt.Syntax

let id_param request =
  match Int64.of_string_opt (Dream.param request "id") with
  | Some id -> Ok id
  | None -> Error (App_error.Invalid_request "invalid todo id")

let endpoints ~(service : Todo_service.t) ~public_todos_url =
  let response_json = Todo_dto.response_json ~public_todos_url in

  let get_all request =
    let* result = service.list () in
    match result with
    | Ok todos -> Http.json (`List (List.map response_json todos))
    | Error error -> Http.respond_error request error
  in

  let get_one request =
    match id_param request with
    | Error error -> Http.respond_error request error
    | Ok id ->
        let* result = service.get id in
        (match result with
        | Ok todo -> Http.json (response_json todo)
        | Error error -> Http.respond_error request error)
  in

  let create request =
    let* decoded = Http.decode_body Todo_dto.create_request_of_yojson request in
    match decoded with
    | Error error -> Http.respond_error request error
    | Ok body ->
        let* result = service.create (Todo_dto.create_command body) in
        (match result with
        | Ok todo -> Http.json ~status:`Created (response_json todo)
        | Error error -> Http.respond_error request error)
  in

  let patch request =
    match id_param request with
    | Error error -> Http.respond_error request error
    | Ok id ->
        let* decoded = Http.decode_body Todo_dto.patch_request_of_yojson request in
        (match decoded with
        | Error error -> Http.respond_error request error
        | Ok body ->
            let* result = service.patch id (Todo_dto.patch_command body) in
            (match result with
            | Ok todo -> Http.json (response_json todo)
            | Error error -> Http.respond_error request error))
  in

  let delete_one request =
    match id_param request with
    | Error error -> Http.respond_error request error
    | Ok id ->
        let* result = service.delete id in
        (match result with
        | Ok () -> Dream.empty `No_Content
        | Error error -> Http.respond_error request error)
  in

  let delete_all request =
    let* result = service.delete_all () in
    match result with
    | Ok () -> Dream.empty `No_Content
    | Error error -> Http.respond_error request error
  in

  let response_schema = Todo_dto.response_openapi_schema in
  let todo_response status description =
    Endpoint.response ~status ~description ~schema:response_schema ()
  in
  let id_parameter =
    Endpoint.parameter ~name:"id" ~location:`Path ~required:true
      ~description:"Todo identifier" Endpoint.integer_schema
  in
  [ Endpoint.get "/todos" get_all ~tags:[ "Todos" ]
      ~summary:"List todos" ~operation_id:"listTodos"
      ~responses:
        [ Endpoint.response ~status:"200" ~description:"Todos"
            ~schema:(`Assoc [ ("type", `String "array");
                              ("items", response_schema) ]) () ];
    Endpoint.post "/todos" create ~tags:[ "Todos" ]
      ~summary:"Create a todo" ~operation_id:"createTodo"
      ~request_schema:Todo_dto.create_request_openapi_schema
      ~responses:[ todo_response "201" "Todo created" ];
    Endpoint.delete "/todos" delete_all ~tags:[ "Todos" ]
      ~summary:"Delete all todos" ~operation_id:"deleteAllTodos"
      ~responses:[ Endpoint.response ~status:"204" ~description:"Todos deleted" () ];
    Endpoint.get "/todos/:id" get_one ~tags:[ "Todos" ]
      ~summary:"Get a todo" ~operation_id:"getTodo" ~parameters:[ id_parameter ]
      ~responses:[ todo_response "200" "Todo" ];
    Endpoint.patch "/todos/:id" patch ~tags:[ "Todos" ]
      ~summary:"Update a todo" ~operation_id:"updateTodo"
      ~parameters:[ id_parameter ]
      ~request_schema:Todo_dto.patch_request_openapi_schema
      ~responses:[ todo_response "200" "Todo updated" ];
    Endpoint.delete "/todos/:id" delete_one ~tags:[ "Todos" ]
      ~summary:"Delete a todo" ~operation_id:"deleteTodo"
      ~parameters:[ id_parameter ]
      ~responses:[ Endpoint.response ~status:"204" ~description:"Todo deleted" () ] ]

let routes ~service ~public_todos_url =
  endpoints ~service ~public_todos_url |> Endpoint.dream_routes

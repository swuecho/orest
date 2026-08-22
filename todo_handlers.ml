open Lwt.Syntax

module Runtime = Sqlc_ocaml_runtime_lwt

let int64_param request =
  match Int64.of_string_opt (Dream.param request "id") with
  | Some id -> Ok id
  | None -> Error "invalid todo id"

let routes ~pool ~public_todos_url =
  let with_database operation = Runtime.Database.use pool operation in
  let todo_row_json = Api_types.todo_row_json ~public_todos_url in

  let get_all request =
    let* result = with_database (fun db -> Queries.ListTodos.execute db ()) in
    match result with
    | Ok todos -> Http.json (`List (List.map todo_row_json todos))
    | Error db_error -> Http.database_error request db_error
  in

  let get_one request =
    match int64_param request with
    | Error message -> Http.error message
    | Ok id ->
        let* result = with_database (fun db -> Queries.GetTodo.execute db { id }) in
        (match result with
        | Ok (todo :: _) -> Http.json (todo_row_json todo)
        | Ok [] -> Http.error ~status:`Not_Found "todo not found"
        | Error db_error -> Http.database_error request db_error)
  in

  let create request =
    let* body = Http.decode_body Api_types.create_body_of_yojson request in
    match body with
    | Error message -> Http.error message
    | Ok body ->
        let params : Queries.CreateTodo.params =
          { title = body.title; completed = body.completed; todo_order = body.order }
        in
        let* result = with_database (fun db -> Queries.CreateTodo.execute db params) in
        (match result with
        | Ok todo -> Http.json ~status:`Created (todo_row_json todo)
        | Error db_error -> Http.database_error request db_error)
  in

  let patch request =
    match int64_param request with
    | Error message -> Http.error message
    | Ok id ->
        let* body = Http.decode_body Api_types.patch_body_of_yojson request in
        (match body with
        | Error message -> Http.error message
        | Ok body ->
            let params : Queries.PatchTodo.params =
              { id; title = body.title; completed = body.completed; todo_order = body.order }
            in
            let* result = with_database (fun db -> Queries.PatchTodo.execute db params) in
            (match result with
            | Ok (updated :: _) -> Http.json (todo_row_json updated)
            | Ok [] -> Http.error ~status:`Not_Found "todo not found"
            | Error db_error -> Http.database_error request db_error))
  in

  let delete_one request =
    match int64_param request with
    | Error message -> Http.error message
    | Ok id ->
        let* result = with_database (fun db -> Queries.DeleteTodo.execute db { id }) in
        (match result with
        | Ok () -> Dream.empty `No_Content
        | Error db_error -> Http.database_error request db_error)
  in

  let delete_all request =
    let* result = with_database (fun db -> Queries.DeleteAllTodos.execute db ()) in
    match result with
    | Ok () -> Dream.empty `No_Content
    | Error db_error -> Http.database_error request db_error
  in

  [ Dream.get "/todos" get_all;
    Dream.post "/todos" create;
    Dream.delete "/todos" delete_all;
    Dream.get "/todos/:id" get_one;
    Dream.patch "/todos/:id" patch;
    Dream.delete "/todos/:id" delete_one ]

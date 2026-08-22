open Lwt.Syntax

module Runtime = Sqlc_ocaml_runtime_lwt

let database_url =
  Sys.getenv_opt "DATABASE_URL"
  |> Option.value ~default:"postgresql://todo:todo@localhost:5439/todobackend"

let public_todos_url =
  Sys.getenv_opt "PUBLIC_TODOS_URL"
  |> Option.value ~default:"http://localhost:8080/todos"

let pool = Runtime.Pool.connect_uri_exn database_url

let cors_headers =
  [ ("Access-Control-Allow-Origin", "*");
    ("Access-Control-Allow-Headers", "Accept, Content-Type");
    ("Access-Control-Allow-Methods", "GET, HEAD, POST, DELETE, OPTIONS, PUT, PATCH") ]

let cors inner request =
  let* response = inner request in
  List.iter (fun (name, value) -> Dream.add_header response name value) cors_headers;
  Lwt.return response

let json ?(status = `OK) value =
  Dream.json ~status (Yojson.Safe.to_string value)

let error ?(status = `Bad_Request) message =
  json ~status (`Assoc [ ("error", `String message) ])

let database_error request db_error =
  Dream.error (fun log ->
      log ~request "Database operation failed: %s" (Caqti_error.show db_error));
  error ~status:`Internal_Server_Error "internal server error"

let with_database operation = Runtime.Database.use pool operation

let todo_json ~id ~title ~completed ~order =
  `Assoc
    [ ("title", `String title);
      ("completed", `Bool completed);
      ("order", `Int (Int32.to_int order));
      ("url", `String (Printf.sprintf "%s/%Ld" public_todos_url id)) ]

let todo_row_json (row : Queries.todo_row) =
  todo_json ~id:row.id ~title:row.title ~completed:row.completed ~order:row.order

type create_body =
  { title : string;
    completed : bool [@default false];
    order : int32 [@default 0l] }
[@@deriving of_yojson]

type patch_body =
  { title : string option [@default None];
    completed : bool option [@default None];
    order : int32 option [@default None] }
[@@deriving of_yojson]

let int64_param request =
  match Int64.of_string_opt (Dream.param request "id") with
  | Some id -> Ok id
  | None -> Error "invalid todo id"

let decode_body decoder request =
  let* body = Dream.body request in
  try
    Yojson.Safe.from_string body |> decoder |> Lwt.return
  with Yojson.Json_error message -> Lwt.return (Error message)

let get_all request =
  let* result = with_database (fun db -> Queries.ListTodos.execute db ()) in
  match result with
  | Ok todos -> json (`List (List.map todo_row_json todos))
  | Error db_error -> database_error request db_error

let get_one request =
  match int64_param request with
  | Error message -> error message
  | Ok id ->
      let* result = with_database (fun db -> Queries.GetTodo.execute db { id }) in
      (match result with
      | Ok (todo :: _) -> json (todo_row_json todo)
      | Ok [] -> error ~status:`Not_Found "todo not found"
      | Error db_error -> database_error request db_error)

let create request =
  let* body = decode_body create_body_of_yojson request in
  match body with
  | Error message -> error message
  | Ok body ->
      let params : Queries.CreateTodo.params =
        { title = body.title; completed = body.completed; todo_order = body.order }
      in
      let* result = with_database (fun db -> Queries.CreateTodo.execute db params) in
      (match result with
      | Ok todo -> json ~status:`Created (todo_row_json todo)
      | Error db_error -> database_error request db_error)

let patch request =
  match int64_param request with
  | Error message -> error message
  | Ok id ->
      let* body = decode_body patch_body_of_yojson request in
      (match body with
      | Error message -> error message
      | Ok body ->
          let params : Queries.PatchTodo.params =
            { id; title = body.title; completed = body.completed; todo_order = body.order }
          in
          let* result = with_database (fun db -> Queries.PatchTodo.execute db params) in
          (match result with
          | Ok (updated :: _) -> json (todo_row_json updated)
          | Ok [] -> error ~status:`Not_Found "todo not found"
          | Error db_error -> database_error request db_error))

let delete_one request =
  match int64_param request with
  | Error message -> error message
  | Ok id ->
      let* result = with_database (fun db -> Queries.DeleteTodo.execute db { id }) in
      (match result with
      | Ok () -> Dream.empty `No_Content
      | Error db_error -> database_error request db_error)

let delete_all request =
  let* result = with_database (fun db -> Queries.DeleteAllTodos.execute db ()) in
  match result with
  | Ok () -> Dream.empty `No_Content
  | Error db_error -> database_error request db_error

let options _request = Dream.empty `No_Content

let () =
  Dream.run ~interface:"0.0.0.0" ~port:8080
  @@ Dream.logger
  @@ cors
  @@ Dream.router
       [ Dream.options "/**" options;
         Dream.get "/todos" get_all;
         Dream.post "/todos" create;
         Dream.delete "/todos" delete_all;
         Dream.get "/todos/:id" get_one;
         Dream.patch "/todos/:id" patch;
         Dream.delete "/todos/:id" delete_one ]

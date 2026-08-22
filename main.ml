open Lwt.Syntax

module Runtime = Sqlc_ocaml_runtime_lwt

let database_url =
  Sys.getenv_opt "DATABASE_URL"
  |> Option.value ~default:"postgresql://todo:todo@localhost:5439/todobackend"

let public_todos_url =
  Sys.getenv_opt "PUBLIC_TODOS_URL"
  |> Option.value ~default:"http://localhost:8080/todos"

let cors_headers =
  [ ("Access-Control-Allow-Origin", "*");
    ("Access-Control-Allow-Headers", "Accept, Content-Type");
    ("Access-Control-Allow-Methods", "GET, HEAD, POST, DELETE, OPTIONS, PUT, PATCH") ]

let cors inner request =
  let* response = inner request in
  List.iter (fun (name, value) -> Dream.add_header response name value) cors_headers;
  Lwt.return response

let options _request = Dream.empty `No_Content

let () =
  let pool = Runtime.Pool.connect_uri_exn database_url in
  let todo_routes = Todo_handlers.routes ~pool ~public_todos_url in
  Dream.run ~interface:"0.0.0.0" ~port:8080
  @@ Dream.logger
  @@ cors
  @@ Dream.router (Dream.options "/**" options :: todo_routes)

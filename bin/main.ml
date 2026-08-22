module Runtime = Sqlc_ocaml_runtime_lwt

let options _request = Dream.empty `No_Content

let () =
  let config = Config.load () in
  let pool = Runtime.Pool.connect_uri_exn config.database_url in

  let repository = Postgres_todo_repository.create pool in
  let service = Todo_service.create repository in

  let realworld_repository = Postgres_realworld_repository.create pool in
  let realworld_service =
    Realworld_service.create ~secret:config.jwt_secret realworld_repository
  in


  let todo_routes =
    Todo_controller.routes ~service ~public_todos_url:config.public_todos_url
  in

  let realworld_routes = Realworld_controller.routes ~service:realworld_service in
  Dream.run ~interface:config.interface ~port:config.port
  @@ Dream.logger
  @@ Middleware.cors ~allow_origin:config.cors_allow_origin
  @@ Dream.router (Dream.options "/**" options :: realworld_routes @ todo_routes)

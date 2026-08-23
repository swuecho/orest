module Runtime = Sqlc_ocaml_runtime_lwt

let options _request = Dream.empty `No_Content

let () =
  let config = Config.load () in
  let pool = Runtime.Pool.connect_uri_exn config.database_url in

  let repository = Postgres_todo_repository.create pool in
  let service = Todo_service.create repository in

  let users = Postgres_realworld_user_repository.create pool in
  let profiles = Postgres_realworld_profile_repository.create pool in
  let articles = Postgres_realworld_article_repository.create pool in
  let comments = Postgres_realworld_comment_repository.create pool in
  let tags = Postgres_realworld_tag_repository.create pool in
  let realworld_service =
    Realworld_service.create ~secret:config.jwt_secret ~users ~profiles
      ~articles ~comments ~tags
  in


  let todo_routes =
    Todo_controller.routes ~service ~public_todos_url:config.public_todos_url
  in

  let realworld_routes = Realworld_controller.routes realworld_service in
  Dream.run ~interface:config.interface ~port:config.port
  @@ Dream.logger
  @@ Middleware.cors ~allow_origin:config.cors_allow_origin
  @@ Dream.router (Dream.options "/**" options :: realworld_routes @ todo_routes)

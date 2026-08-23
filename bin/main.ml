let options _request = Dream.empty `No_Content

let health_routes database =
  let live _request = Dream.json {|{"status":"up"}|} in
  let ready request =
    Database.readiness database |> Lwt.map (function
      | Ok () -> Dream.response ~status:`OK {|{"status":"up"}|}
      | Error (App_error.Repository_failure details) ->
          Dream.error (fun log ->
              log ~request "Database readiness check failed: %s" details);
          Dream.response ~status:`Service_Unavailable {|{"status":"down"}|}
      | Error _ ->
          Dream.error (fun log ->
              log ~request "Database readiness check failed unexpectedly");
          Dream.response ~status:`Service_Unavailable {|{"status":"down"}|})
  in
  [ Dream.get "/health/live" live; Dream.get "/health/ready" ready ]

let () =
  let config = Config.load () in
  let database = Database.connect_uri_exn config.database_url in

  let repository = Postgres_todo_repository.create database in
  let service = Todo_service.create repository in

  let users = Postgres_realworld_user_repository.create database in
  let profiles = Postgres_realworld_profile_repository.create database in
  let articles = Postgres_realworld_article_repository.create database in
  let comments = Postgres_realworld_comment_repository.create database in
  let tags = Postgres_realworld_tag_repository.create database in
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
  @@ Dream.router
       (Dream.options "/**" options :: health_routes database
      @ realworld_routes @ todo_routes)

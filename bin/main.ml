let options _request = Dream.empty `No_Content

let () =
  let config = Config.load () in
  let database = Database.connect_uri_exn config.database_url in
  let clock = Runtime.Clock.create ~now:Unix.time in
  let randomness =
    Runtime.Randomness.create ~bytes:Mirage_crypto_rng_unix.getrandom
  in

  let repository = Postgres_todo_repository.create database in
  let service = Todo_service.create repository in

  let user_repository = Postgres_realworld_user_repository.create database in
  let profile_repository = Postgres_realworld_profile_repository.create database in
  let article_repository = Postgres_realworld_article_repository.create database in
  let comment_repository = Postgres_realworld_comment_repository.create database in
  let tag_repository = Postgres_realworld_tag_repository.create database in
  let users =
    Realworld_user_service.create ~clock ~password_hashing:Password_hasher.runtime
      ~secret:config.jwt_secret ~users:user_repository ~profiles:profile_repository
  in
  let profiles = Realworld_profile_service.create profile_repository in
  let articles = Realworld_article_service.create ~randomness article_repository in
  let comments =
    Realworld_comment_service.create ~find_article:article_repository.get
      ~comments:comment_repository
  in
  let tags = Realworld_tag_service.create tag_repository in
  let todo_routes =
    Todo_controller.endpoints ~service ~public_todos_url:config.public_todos_url
  in

  let realworld_endpoints =
    Realworld_controller.endpoints ~users ~profiles ~articles ~comments ~tags
  in
  let health_endpoints =
    Health_controller.endpoints ~readiness:(fun () -> Database.readiness database)
  in
  let documented_endpoints = health_endpoints @ todo_routes @ realworld_endpoints in
  Dream.run ~interface:config.interface ~port:config.port
  @@ Dream.logger
  @@ Middleware.cors ~allow_origin:config.cors_allow_origin
  @@ Dream.router
       ((Dream.options "/**" options :: Api_docs.routes documented_endpoints)
       @ Endpoint.dream_routes documented_endpoints)

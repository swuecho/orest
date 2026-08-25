open Lwt.Syntax

let options _request = Dream.empty `No_Content

let health_endpoints database =
  let live _request = Http.json (Health_dto.json "up") in
  let ready request =
    let* readiness = Database.readiness database in
    match readiness with
      | Ok () -> Http.json (Health_dto.json "up")
      | Error (App_error.Repository_failure details) ->
          Dream.error (fun log ->
              log ~request "Database readiness check failed: %s" details);
          Http.json ~status:`Service_Unavailable (Health_dto.json "down")
      | Error _ ->
          Dream.error (fun log ->
              log ~request "Database readiness check failed unexpectedly");
          Http.json ~status:`Service_Unavailable (Health_dto.json "down")
  in
  let schema = Health_dto.response_openapi_schema in
  [ Endpoint.get "/health/live" live ~tags:[ "Health" ]
      ~summary:"Liveness check" ~operation_id:"getLiveness"
      ~responses:
        [ Endpoint.response ~status:"200" ~description:"Process is running"
            ~schema () ];
    Endpoint.get "/health/ready" ready ~tags:[ "Health" ]
      ~summary:"Readiness check" ~operation_id:"getReadiness"
      ~responses:
        [ Endpoint.response ~status:"200" ~description:"Database is ready"
            ~schema ();
          Endpoint.response ~status:"503" ~description:"Database is unavailable"
            ~schema () ] ]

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
    Todo_controller.endpoints ~service ~public_todos_url:config.public_todos_url
  in

  let realworld_endpoints = Realworld_controller.endpoints realworld_service in
  let documented_endpoints =
    health_endpoints database @ todo_routes @ realworld_endpoints
  in
  Dream.run ~interface:config.interface ~port:config.port
  @@ Dream.logger
  @@ Middleware.cors ~allow_origin:config.cors_allow_origin
  @@ Dream.router
       (Dream.options "/**" options :: Api_docs.routes documented_endpoints
      @ Endpoint.dream_routes documented_endpoints)

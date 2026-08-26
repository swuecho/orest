let options _request = Dream.empty `No_Content

let stop_on_signals serve =
  let stop, signal_stop = Lwt.wait () in
  let stop_requested = ref false in
  let request_stop _signal =
    if not !stop_requested then begin
      stop_requested := true;
      Lwt.wakeup_later signal_stop ()
    end
  in
  let handlers =
    [
      Lwt_unix.on_signal Sys.sigint request_stop;
      Lwt_unix.on_signal Sys.sigterm request_stop;
    ]
  in
  Lwt.finalize
    (fun () -> serve stop)
    (fun () ->
      List.iter Lwt_unix.disable_signal_handler handlers;
      Lwt.return_unit)

let serve (config : Config.t) database stop =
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
  let shutdown = Server_shutdown.create () in
  let handler =
    Server_shutdown.middleware shutdown
    @@ Dream.logger
    @@ Middleware.cors ~allow_origin:config.cors_allow_origin
    @@ Dream.router
         ((Dream.options "/**" options :: Api_docs.routes documented_endpoints)
         @ Endpoint.dream_routes documented_endpoints)
  in
  Lwt.finalize
    (fun () ->
      Dream.serve ~interface:config.interface ~port:config.port ~stop handler)
    (fun () ->
      Server_shutdown.begin_shutdown shutdown;
      Server_shutdown.await_drained shutdown)

let database_resource database_url =
  Scoped_resource.make
    ~acquire:(fun () -> Database.connect_uri database_url |> Lwt.return)
    ~release:Database.close

let () =
  let config = Config.load () in
  let application =
    Scoped_resource.use (database_resource config.database_url) (fun database ->
        let open Lwt.Syntax in
        let+ () = stop_on_signals (serve config database) in
        Ok ())
  in
  match Lwt_main.run application with
  | Ok () -> ()
  | Error
      (App_error.Infrastructure_failure
        (failure : App_error.infrastructure_failure)) ->
      failwith
        (Printf.sprintf "%s operation %s failed (%s): %s" failure.component
           failure.operation
           (App_error.infrastructure_kind_name failure.kind)
           failure.diagnostic)
  | Error _ -> failwith "application startup failed"

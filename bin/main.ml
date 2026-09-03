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
  let randomness = Runtime.Randomness.create ~bytes:Mirage_crypto_rng_unix.getrandom in

  let repository = Postgres_todo_repository.create database in
  let service = Todo_service.create repository in

  let user_repository = Postgres_realworld_user_repository.create database in
  let profile_repository = Postgres_realworld_profile_repository.create database in
  let article_repository = Postgres_realworld_article_repository.create database in
  let comment_repository = Postgres_realworld_comment_repository.create database in
  let tag_repository = Postgres_realworld_tag_repository.create database in
  let tokens =
    Jwt_token_service.create ~now:Unix.time
      ~secret:(Config.Jwt_secret.to_string config.jwt_secret)
      ~lifetime:(float_of_int config.jwt_lifetime_seconds)
  in
  let users =
    Realworld_user_service.create ~tokens
      ~password_hasher:Argon2_password_hasher.service ~users:user_repository
      ~profiles:profile_repository
  in
  let profiles = Realworld_profile_service.create profile_repository in
  let articles = Realworld_article_service.create ~randomness article_repository in
  let comments =
    Realworld_comment_service.create ~find_article:article_repository.get
      ~comments:comment_repository
  in
  let tags = Realworld_tag_service.create tag_repository in
  let todo_routes =
    Todo_controller.endpoints ~service
      ~public_todos_url:(Config.Public_url.to_string config.public_todos_url)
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
    @@ Http.limit_json_body ~max_bytes:config.max_json_body_bytes
    @@ Dream.router
         ((Dream.options "/**" options :: Api_docs.routes documented_endpoints)
         @ Endpoint.dream_routes documented_endpoints)
  in
  Lwt.finalize
    (fun () ->
      Dream.serve ~interface:config.interface
        ~port:(Config.Port.to_int config.port)
        ~stop handler)
    (fun () ->
      Server_shutdown.begin_shutdown shutdown;
      let open Lwt.Syntax in
      let+ outcome =
        Server_shutdown.await_drained_within ~timeout:config.shutdown_timeout_seconds
          shutdown
      in
      match outcome with
      | `Drained -> ()
      | `Timed_out ->
          Dream.warning (fun log ->
              log "shutdown timed out after %.0fs with %d requests still active"
                config.shutdown_timeout_seconds
                (Server_shutdown.active_requests shutdown)))

let database_resource database_url =
  Scoped_resource.make
    ~acquire:(fun () -> Database.connect_uri database_url |> Lwt.return)
    ~release:Database.close

let run (config : Config.t) =
  let application =
    Scoped_resource.use
      (database_resource (Config.Database_url.to_string config.database_url))
      (fun database ->
        let open Lwt.Syntax in
        let+ () = stop_on_signals (serve config database) in
        Ok ())
  in
  match Lwt_main.run application with
  | Ok () -> 0
  | Error
      (App_error.Infrastructure_failure (failure : App_error.infrastructure_failure)) ->
      Printf.eprintf "%s operation %s failed (%s): %s\n%!" failure.component
        failure.operation
        (App_error.infrastructure_kind_name failure.kind)
        failure.diagnostic;
      1
  | Error _ ->
      prerr_endline "application startup failed";
      1

let () =
  let exit_code =
    match Config.load () with
    | Ok config -> run config
    | Error errors ->
        List.iter
          (fun error ->
            Printf.eprintf "configuration error: %s\n" (Config.error_message error))
          errors;
        2
  in
  if exit_code <> 0 then exit exit_code

let telemetry (config : Config.t) =
  match config.otel_exporter_otlp_endpoint with
  | None -> (App_telemetry.noop, fun () -> Lwt.return_unit)
  | Some endpoint ->
      Otel_telemetry.exporter ~endpoint ~service_name:config.otel_service_name ()

let serve (config : Config.t) database =
  let ports : App.ports =
    {
      accounts = Postgres_account_repository.create database;
      entries = Postgres_entry_repository.create database;
      workspace = Postgres_workspace_repository.create database;
      api_keys = Postgres_api_key_repository.create database;
      transaction = Postgres_transaction.create database;
    }
  in
  let runtime : App.runtime =
    {
      tokens =
        Jwt_token_service.create ~now:Unix.time
          ~secret:(Config.Jwt_secret.to_string config.jwt_secret)
          ~lifetime:(float_of_int config.jwt_lifetime_seconds);
      password_hasher = Argon2_password_hasher.service;
      api_key_secret = Random_api_key_secret.create ();
      readiness = (fun () -> Database.readiness database);
    }
  in
  let telemetry, shutdown = telemetry config in
  (* Ten credential attempts per address per minute; Argon2id makes each one costly. *)
  let auth_limiter = Rate_limit.create ~limit:10 ~window_seconds:60. () in
  (* The server returns after the socket is drained; flushing the exporter here keeps the
     last batch of spans from being lost. *)
  Lwt.finalize
    (fun () ->
      Server.run ~title:App.api_title ~telemetry
        ~servers:[ Config.Public_url.to_string config.public_api_url ]
        ~middleware:
          [ App.auth_rate_limit ~trusted_proxies:config.trusted_proxies auth_limiter ]
        config.server
        (App.endpoints ~runtime ports))
    shutdown

let database_resource (config : Config.t) =
  Scoped_resource.make
    ~acquire:(fun () ->
      Database.connect_uri ?statement_timeout_ms:config.database_statement_timeout_ms
        (Config.Database_url.to_string config.database_url)
      |> Lwt.return)
    ~release:Database.close

let run (config : Config.t) =
  let application =
    Scoped_resource.use (database_resource config) (fun database ->
        let open Lwt.Syntax in
        let+ () = serve config database in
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

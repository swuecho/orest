let serve (config : Config.t) database =
  let ports : App.ports =
    {
      todos = Postgres_todo_repository.create database;
      users = Postgres_realworld_user_repository.create database;
      profiles = Postgres_realworld_profile_repository.create database;
      articles = Postgres_realworld_article_repository.create database;
      comments = Postgres_realworld_comment_repository.create database;
      tags = Postgres_realworld_tag_repository.create database;
      entries = Postgres_entry_repository.create database;
      workspace = Postgres_workspace_repository.create database;
    }
  in
  let runtime : App.runtime =
    {
      randomness = Runtime.Randomness.create ~bytes:Mirage_crypto_rng_unix.getrandom;
      tokens =
        Jwt_token_service.create ~now:Unix.time
          ~secret:(Config.Jwt_secret.to_string config.jwt_secret)
          ~lifetime:(float_of_int config.jwt_lifetime_seconds);
      password_hasher = Argon2_password_hasher.service;
      readiness = (fun () -> Database.readiness database);
    }
  in
  Server.run ~title:App.api_title config.server (App.endpoints ~config ~runtime ports)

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

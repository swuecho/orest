type t = {
  config : Config.t;
  ports : App.ports;
  shutdown : Server_shutdown.t;
  handler : Dream.handler;
  operations : Api_contract.operation list;
}

type reply = Http_harness.reply = {
  status : int;
  body : string;
  headers : (string * string) list;
}

let config ?(env = []) () =
  match Config.load_from (fun name -> List.assoc_opt name env) with
  | Ok config -> config
  | Error errors ->
      invalid_arg
        ("harness configuration: "
        ^ String.concat "; " (List.map Config.error_message errors))

let password_hasher =
  {
    Password_hasher.hash =
      (fun password ->
        Password_hash.of_string ("fake:" ^ New_password.to_string password));
    verify =
      (fun ~password hash ->
        String.equal
          (Password_hash.to_string hash)
          ("fake:" ^ Password.to_string password));
  }

(* Deterministic, hash-free machine credentials: the stored hash is the secret itself,
   so a test can assert on the returned value directly. *)
let api_key_counter = ref 0

let api_key_secret : Api_key_secret.t =
  let generate () =
    incr api_key_counter;
    let secret = Printf.sprintf "osk_test%d" !api_key_counter in
    ({ Api_key_secret.secret; prefix = "osk_test"; token_hash = secret }
      : Api_key_secret.generated)
  in
  {
    Api_key_secret.generate;
    hash = (fun value -> value);
    is_key = (fun value -> String.starts_with ~prefix:"osk_" value);
  }

let runtime ?(readiness = fun () -> App_effect.return ()) ~(config : Config.t) () :
    App.runtime =
  {
    tokens =
      Jwt_token_service.create ~now:Unix.time
        ~secret:(Config.Jwt_secret.to_string config.jwt_secret)
        ~lifetime:(float_of_int config.jwt_lifetime_seconds);
    password_hasher;
    api_key_secret;
    readiness;
  }

(* The adapters [bin/main.ml] wires, over [database]. *)
let postgres_ports database : App.ports =
  {
    accounts = Postgres_account_repository.create database;
    entries = Postgres_entry_repository.create database;
    workspace = Postgres_workspace_repository.create database;
    api_keys = Postgres_api_key_repository.create database;
    transaction = Postgres_transaction.create database;
  }

let or_fail what = function
  | Ok value -> value
  | Error (App_error.Infrastructure_failure failure) ->
      failwith (Printf.sprintf "test database: %s: %s" what failure.diagnostic)
  | Error error ->
      failwith
        (Printf.sprintf "test database: %s: %s" what (Error_policy.error_message error))

(* Ports for reading the contract only. A Caqti pool connects on first use, and the
   contract is built without calling a port, so nothing ever connects. *)
let contract_endpoints () =
  let config = config () in
  let database =
    Database.connect_uri "postgresql://contract-only.invalid/unused"
    |> or_fail "contract pool"
  in
  App.endpoints ~runtime:(runtime ~config ()) (postgres_ports database)

(* One database per test process, so test executables that dune runs in parallel never
   share rows. It is built by the migrations (embedded at build time as
   {!Migrations_sql.text}), emptied before every test, and dropped at exit. *)
let server_url () =
  match Sys.getenv_opt "DATABASE_URL" with
  | Some url -> url
  | None -> "postgresql://orest:orest@localhost:5439/orest"

let exec url sql =
  let open Caqti_request.Infix in
  let request = (Caqti_type.unit ->. Caqti_type.unit) ~oneshot:true sql in
  Caqti_lwt_unix.with_connection (Uri.of_string url) (fun (module C) ->
      C.exec request ())
  |> Lwt_main.run
  |> Result.map_error Caqti_error.show

(* The [-- +migrate up] half of every migration, in file order, split into statements.
   The migrations hold no function bodies, so a semicolon always ends a statement. *)
let migration_statements =
  let up = ref false in
  Migrations_sql.text |> String.split_on_char '\n'
  |> List.filter (fun line ->
      match String.trim line with
      | "-- +migrate up" ->
          up := true;
          false
      | "-- +migrate down" ->
          up := false;
          false
      | line -> !up && not (String.starts_with ~prefix:"--" line))
  |> String.concat "\n" |> String.split_on_char ';' |> List.map String.trim
  |> List.filter (fun statement -> statement <> "")

(* Every table the migrations left, emptied with its sequences reset, so ids restart at
   1 for each test. *)
let empty =
  {|DO $$ DECLARE tables text; BEGIN
      SELECT string_agg(quote_ident(tablename), ', ') INTO tables
      FROM pg_tables WHERE schemaname = 'public';
      IF tables IS NOT NULL THEN
        EXECUTE 'TRUNCATE ' || tables || ' RESTART IDENTITY CASCADE';
      END IF;
    END $$|}

let fail_setup url error =
  failwith
    (Printf.sprintf
       "cannot prepare the test database on %s (%s). Start PostgreSQL with `docker \
        compose up -d db`, or set DATABASE_URL to a server this user may create \
        databases on."
       url error)

let database =
  lazy
    (let server = server_url () in
     let name = Printf.sprintf "orest_test_%d" (Unix.getpid ()) in
     let url = Uri.with_path (Uri.of_string server) ("/" ^ name) |> Uri.to_string in
     let run url sql =
       match exec url sql with Ok () -> () | Error error -> fail_setup server error
     in
     run server (Printf.sprintf "DROP DATABASE IF EXISTS %s WITH (FORCE)" name);
     run server (Printf.sprintf "CREATE DATABASE %s" name);
     List.iter (run url) migration_statements;
     let database = Database.connect_uri url |> or_fail "connect" in
     at_exit (fun () ->
         Lwt_main.run (Database.close database);
         ignore
           (exec server (Printf.sprintf "DROP DATABASE IF EXISTS %s WITH (FORCE)" name)));
     (url, database))

let ports () =
  let url, database = Lazy.force database in
  (match exec url empty with Ok () -> () | Error error -> fail_setup url error);
  postgres_ports database

let create ?env ?(configure_ports = Fun.id) ?readiness () =
  let config = config ?env () in
  let ports = configure_ports (ports ()) in
  let shutdown = Server_shutdown.create () in
  let runtime = runtime ?readiness ~config () in
  let endpoints = App.endpoints ~runtime ports in
  {
    config;
    ports;
    shutdown;
    handler = App.handler ~logger:false ~config ~shutdown ~runtime ports;
    operations = Endpoint.contracts endpoints;
  }

let token_scheme = "Bearer"

let request ?token ?json ?headers ?method_ target =
  Http_harness.request ~token_scheme ?token ?json ?headers ?method_ target

let send harness ?(validate = true) ?token ?json ?headers ?method_ target =
  if validate then
    Conformance.send harness.handler harness.operations ~token_scheme ?token ?json
      ?headers ?method_ target
  else
    Http_harness.send harness.handler ~token_scheme ?token ?json ?headers ?method_
      target

let client ?token harness =
  Orest_web_client.Client.make
    ~token:(fun () -> token)
    ~transport:
      (Conformance.transport harness.operations
         (Dream_adapter.transport harness.handler))
    ~base_url:"http://localhost" ()

let json = Http_harness.json

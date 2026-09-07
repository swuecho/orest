type t = {
  config : Config.t;
  ports : App.ports;
  shutdown : Server_shutdown.t;
  handler : Dream.handler;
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
  Password_hasher.create
    ~hash:(fun password ->
      Password_hash.of_string ("fake:" ^ New_password.to_string password))
    ~verify:(fun ~password hash ->
      String.equal (Password_hash.to_string hash) ("fake:" ^ Password.to_string password))

let randomness () =
  let counter = ref 0 in
  Runtime.Randomness.create ~bytes:(fun count ->
      incr counter;
      String.init count (fun index -> Char.chr ((!counter + index) land 0xff)))

let runtime ?(readiness = fun () -> App_effect.return ()) ~(config : Config.t) () :
    App.runtime =
  {
    randomness = randomness ();
    tokens =
      Jwt_token_service.create ~now:Unix.time
        ~secret:(Config.Jwt_secret.to_string config.jwt_secret)
        ~lifetime:(float_of_int config.jwt_lifetime_seconds);
    password_hasher;
    readiness;
  }

let create ?env ?ports ?(configure_ports = Fun.id) ?readiness () =
  let config = config ?env () in
  let ports = match ports with Some ports -> ports | None -> Fake_ports.create () in
  let ports = configure_ports ports in
  let shutdown = Server_shutdown.create () in
  let runtime = runtime ?readiness ~config () in
  {
    config;
    ports;
    shutdown;
    handler = App.handler ~logger:false ~config ~shutdown ~runtime ports;
  }

let token_scheme = Realworld_endpoint.token_scheme

let request ?token ?json ?headers ?method_ target =
  Http_harness.request ~token_scheme ?token ?json ?headers ?method_ target

let send harness ?token ?json ?headers ?method_ target =
  Http_harness.send harness.handler ~token_scheme ?token ?json ?headers ?method_ target

let json = Http_harness.json

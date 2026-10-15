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

let create ?env ?ports ?(configure_ports = Fun.id) ?readiness () =
  let config = config ?env () in
  let ports = match ports with Some ports -> ports | None -> Fake_ports.create () in
  let ports = configure_ports ports in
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

let json = Http_harness.json

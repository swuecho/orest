module Config = Todo_backend_config.Config

let check_port (settings : Orest_web.Server.settings) =
  try
    match
      Unix.getaddrinfo settings.interface (string_of_int settings.port)
        [ Unix.AI_SOCKTYPE Unix.SOCK_STREAM ]
    with
    | [] ->
        prerr_endline
          "FAIL  INTERFACE cannot be resolved. Use an address on this machine.";
        false
    | address :: _ ->
        let socket =
          Unix.socket address.ai_family address.ai_socktype address.ai_protocol
        in
        Fun.protect
          ~finally:(fun () -> Unix.close socket)
          (fun () ->
            Unix.setsockopt socket Unix.SO_REUSEADDR true;
            Unix.bind socket address.ai_addr;
            (* On macOS, SO_REUSEADDR can permit binding an occupied port until
               listen is called. Probe the same transition as the API server. *)
            Unix.listen socket 1);
        Printf.printf "OK    API port %d is available\n%!" settings.port;
        true
  with Unix.Unix_error (error, _, _) ->
    Printf.eprintf
      "FAIL  Cannot bind the API port (%s). Stop the existing listener or set PORT; \
       check INTERFACE.\n\
       %!"
      (Unix.error_message error);
    false

let check_database config =
  let module Database = Todo_backend_infrastructure.Database in
  let connected =
    try
      match
        Database.connect_uri (Config.Database_url.to_string config.Config.database_url)
      with
      | Error _ -> false
      | Ok database ->
          Lwt_main.run
            (Lwt_unix.with_timeout 3. (fun () ->
                 Lwt.finalize
                   (fun () -> Lwt.map Result.is_ok (Database.readiness database))
                   (fun () -> Database.close database)))
    with _ -> false
  in
  if connected then print_endline "OK    Database connection and credentials work"
  else
    prerr_endline
      "FAIL  Database connection failed or timed out. Run make dev for the managed \
       database, or check DATABASE_URL and credentials.";
  connected

let () =
  let database = ref false in
  Arg.parse
    [
      ( "--database",
        Arg.Set database,
        "Check database connectivity instead of the API port" );
    ]
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "check_environment [--database]";
  match Config.load () with
  | Error errors ->
      List.iter
        (fun error -> Printf.eprintf "FAIL  %s\n%!" (Config.error_message error))
        errors;
      exit 1
  | Ok config ->
      if !database then
        begin if not (check_database config) then exit 1
        end
      else begin
        print_endline "OK    Application configuration is valid";
        if not (check_port config.server) then exit 1
      end

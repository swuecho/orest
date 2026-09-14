let () =
  let output = ref "openapi.json" in
  let server_url = ref "http://localhost:8080" in
  let options =
    [
      ("--output", Arg.Set_string output, "Output JSON file (default: openapi.json)");
      ( "--server-url",
        Arg.Set_string server_url,
        "Base URL included in the OpenAPI servers array" );
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "export_openapi [--output FILE] [--server-url URL]";
  (* Contracts only: the in-memory ports are never invoked. *)
  let config =
    Harness.config
      ~env:
        [
          ("PUBLIC_API_URL", !server_url);
          ("PUBLIC_TODOS_URL", !server_url ^ "/todos");
        ]
      ()
  in
  let document =
    App.endpoints ~config ~runtime:(Harness.runtime ~config ()) (Fake_ports.create ())
    |> Endpoint.contracts
    |> Openapi_document.json ~title:App.api_title
         ~servers:[ Todo_backend_config.Config.Public_url.to_string config.public_api_url ]
  in
  let channel = open_out !output in
  Fun.protect
    ~finally:(fun () -> close_out channel)
    (fun () -> Yojson.Safe.pretty_to_channel channel document)

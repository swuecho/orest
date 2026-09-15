(* Generate an OCaml client from the application's endpoint contract without starting
   Dream or connecting to PostgreSQL. The endpoints are built with contract-only service
   implementations (the in-memory ports), exactly as [export_openapi] does, so the same
   declarations that serve the API produce the client. The client is transport-agnostic;
   the base URL and the transport are chosen when the client is built at runtime. *)

let () =
  let output = ref "client/ocaml/orest_api_client.ml" in
  let runtime_module = ref "Api_client" in
  let options =
    [
      ( "--output",
        Arg.Set_string output,
        "Output OCaml file (default: client/ocaml/orest_api_client.ml)" );
      ( "--runtime-module",
        Arg.Set_string runtime_module,
        "Name of the client runtime module the generated code calls (default: \
         Api_client)" );
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "generate_client [--output FILE] [--runtime-module MODULE]";
  (* The client does not embed a base URL, but configuration loading still requires one;
     a placeholder is enough because no request is ever made while generating. *)
  let config = Harness.config ~env:[ ("PUBLIC_API_URL", "http://localhost:8080") ] () in
  let operations =
    App.endpoints ~runtime:(Harness.runtime ~config ()) (Fake_ports.create ())
    |> Endpoint.contracts
  in
  let source = Client_generator.generate ~runtime_module:!runtime_module operations in
  let directory = Filename.dirname !output in
  if not (Sys.file_exists directory) then Unix.mkdir directory 0o755;
  let channel = open_out !output in
  Fun.protect
    ~finally:(fun () -> close_out channel)
    (fun () -> output_string channel source)

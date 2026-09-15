(* Compare the current endpoint contract against a committed baseline snapshot, so a
   change that would break an existing client fails CI. Build the endpoints with the
   in-memory ports, exactly as the OpenAPI export and the client generator do; no
   database or listening server is needed. *)

let read_file path =
  let channel = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let write_file path contents =
  let channel = open_out path in
  Fun.protect
    ~finally:(fun () -> close_out channel)
    (fun () -> output_string channel contents)

let () =
  let baseline = ref "contract/baseline.json" in
  let update = ref false in
  let options =
    [
      ( "--baseline",
        Arg.Set_string baseline,
        "Contract snapshot to compare against (default: contract/baseline.json)" );
      ("--update", Arg.Set update, "Write the current contract as the baseline and exit");
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "check_contract [--baseline FILE] [--update]";
  let config = Harness.config ~env:[ ("PUBLIC_API_URL", "http://localhost:8080") ] () in
  let current =
    App.endpoints ~runtime:(Harness.runtime ~config ()) (Fake_ports.create ())
    |> Endpoint.contracts
  in
  if !update then begin
    let directory = Filename.dirname !baseline in
    if not (Sys.file_exists directory) then Unix.mkdir directory 0o755;
    write_file !baseline
      (Yojson.Safe.pretty_to_string (Api_contract_diff.Snapshot.to_yojson current)
      ^ "\n");
    Printf.printf "wrote %d operations to %s\n" (List.length current) !baseline
  end
  else if not (Sys.file_exists !baseline) then begin
    Printf.eprintf "no baseline at %s; run with --update to create it\n" !baseline;
    exit 2
  end
  else
    match
      Api_contract_diff.Snapshot.of_yojson
        (Yojson.Safe.from_string (read_file !baseline))
    with
    | Error message ->
        Printf.eprintf "invalid baseline %s: %s\n" !baseline message;
        exit 2
    | Ok old ->
        let current = Api_contract_diff.Snapshot.digest current in
        let changes = Api_contract_diff.diff ~old ~current in
        if changes = [] then
          Printf.printf "contract matches %s (%d operations)\n" !baseline
            (List.length current)
        else begin
          List.iter
            (fun change -> Format.printf "%a\n" Api_contract_diff.pp_change change)
            changes;
          let breaking = List.filter Api_contract_diff.is_breaking changes in
          if breaking <> [] then begin
            Printf.eprintf "%d breaking contract change(s)\n" (List.length breaking);
            exit 1
          end
        end

(* Compare the current endpoint contract against a committed baseline snapshot, so a
   change that would break an existing client fails CI. The operations come from the
   specs, exactly as the OpenAPI export and the client generator read them; no service,
   database, or listening server is needed. *)

(* Compares [current] with the snapshot at [baseline], or writes it there when [update]
   is set. The result is the process exit status: 1 for a breaking change, 2 for a
   missing or unreadable baseline. *)
let run ~baseline ~update current =
  if update then begin
    let directory = Filename.dirname baseline in
    if not (Sys.file_exists directory) then Unix.mkdir directory 0o755;
    Files.write_file baseline
      (Yojson.Safe.pretty_to_string (Api_contract_diff.Snapshot.to_yojson current)
      ^ "\n");
    Printf.printf "wrote %d operations to %s\n" (List.length current) baseline;
    0
  end
  else if not (Sys.file_exists baseline) then begin
    Printf.eprintf "no baseline at %s; run with --update to create it\n" baseline;
    2
  end
  else
    match
      Api_contract_diff.Snapshot.of_yojson
        (Yojson.Safe.from_string (Files.read_file baseline))
    with
    | Error message ->
        Printf.eprintf "invalid baseline %s: %s\n" baseline message;
        2
    | Ok old ->
        let current = Api_contract_diff.Snapshot.digest current in
        let changes = Api_contract_diff.diff ~old ~current in
        if changes = [] then begin
          Printf.printf "contract matches %s (%d operations)\n" baseline
            (List.length current);
          0
        end
        else begin
          List.iter
            (fun change -> Format.printf "%a\n" Api_contract_diff.pp_change change)
            changes;
          let breaking = List.filter Api_contract_diff.is_breaking changes in
          if breaking = [] then 0
          else begin
            Printf.eprintf "%d breaking contract change(s)\n" (List.length breaking);
            1
          end
        end

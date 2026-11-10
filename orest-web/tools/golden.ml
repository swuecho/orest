type target = Print | Output of string | Check of string | Update of string

let options () =
  let target = ref Print in
  ( [
      ("--output", Arg.String (fun path -> target := Output path), "Write to FILE");
      ( "--check",
        Arg.String (fun path -> target := Check path),
        "Exit non-zero if FILE is not the current text" );
      ( "--update",
        Arg.String (fun path -> target := Update path),
        "Write the current text to FILE" );
    ],
    fun () -> !target )

let run ~name ~summary ?regenerate ?explain ~committed ~shown target =
  match target with
  | Print ->
      print_string (shown ());
      0
  | Output path ->
      Files.write_file path (shown ());
      0
  | Update path ->
      Files.write_file path (committed ());
      Printf.printf "wrote %s to %s (%s)\n" name path summary;
      0
  | Check path ->
      if Sys.file_exists path && String.equal (Files.read_file path) (committed ()) then begin
        Printf.printf "%s matches %s (%s)\n" name path summary;
        0
      end
      else begin
        let fix =
          match regenerate with
          | Some command -> Printf.sprintf "run `%s`" command
          | None -> "rerun with --update"
        in
        Printf.eprintf "%s %s is stale; %s to regenerate it\n" name path fix;
        Option.iter
          (fun explain ->
            explain
              ~committed:(if Sys.file_exists path then Files.read_file path else "")
              ~current:(committed ()))
          explain;
        1
      end

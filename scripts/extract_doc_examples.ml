(* Compile documentation itself: every OCaml fence in a registered page belongs to
   one compilation unit. Line directives keep compiler diagnostics in the Markdown. *)

let extract path =
  let channel = open_in path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () ->
      let output = Buffer.create 4096 in
      let rec lines number fence examples =
        match input_line channel with
        | exception End_of_file ->
            if fence <> None then
              Error (Printf.sprintf "%s:%d: unclosed code fence" path number)
            else if examples = 0 then Error (path ^ ": no OCaml examples found")
            else Ok (Buffer.contents output)
        | line -> (
            let trimmed = String.trim line in
            match fence with
            | None when trimmed = "```ocaml" ->
                Buffer.add_string output (Printf.sprintf "# %d %S\n" (number + 1) path);
                lines (number + 1) (Some true) (examples + 1)
            | None when String.starts_with ~prefix:"```" trimmed ->
                lines (number + 1) (Some false) examples
            | Some _ when trimmed = "```" ->
                Buffer.add_char output '\n';
                lines (number + 1) None examples
            | Some true ->
                Buffer.add_string output line;
                Buffer.add_char output '\n';
                lines (number + 1) fence examples
            | _ -> lines (number + 1) fence examples)
      in
      lines 1 None 0)

let () =
  match Array.to_list Sys.argv with
  | [ _; path ] -> (
      match extract path with
      | Ok source -> print_string source
      | Error message ->
          prerr_endline message;
          exit 1)
  | _ ->
      prerr_endline "usage: extract_doc_examples <markdown>";
      exit 2

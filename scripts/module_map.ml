(* Generate a module-level reading map: one row per interface, with the first line of its
   doc comment as the purpose.

   The architecture map answers "which library may depend on which"; this answers the
   reviewer's next question, "which file owns this". `--check FILE` verifies the
   committed copy the same way `make architecture-check` does, so the map cannot drift
   from the interfaces. Modules without an `.mli` are omitted: their surface is derived
   (DTOs and domain records), and the doc comment is the reading interface. *)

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

let trim = String.trim

(* The first line of the first [(** ... *)] comment, without the opening delimiter. *)
let purpose text =
  match String.index_opt text '\n' with
  | None -> ""
  | Some _ -> (
      let rec find index =
        if index + 2 >= String.length text then None
        else if String.sub text index 3 = "(**" then Some (index + 3)
        else find (index + 1)
      in
      match find 0 with
      | None -> ""
      | Some start ->
          let stop =
            match String.index_from_opt text start '\n' with
            | Some stop -> stop
            | None -> String.length text
          in
          let line = String.sub text start (stop - start) in
          (* A single-line [(** purpose *)] carries the closing delimiter on the line. *)
          let line =
            match String.index_opt line '*' with
            | Some at when at > 0 && line.[at - 1] = ' ' -> String.sub line 0 (at - 1)
            | _ -> line
          in
          trim line)

let excluded name =
  String.starts_with ~prefix:"_build" name
  || name = "node_modules" || name = ".git" || name = "_opam"
  || (String.length name > 0 && name.[0] = '.')

let rec interface_files directory =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.fold_left
        (fun files name ->
          if excluded name then files
          else
            let path = Filename.concat directory name in
            if Sys.is_directory path then
              if Filename.basename path = "test" then files
              else interface_files path @ files
            else if Filename.check_suffix name ".mli" then path :: files
            else files)
        [] entries

let capitalize name =
  if String.length name = 0 then name
  else
    String.make 1 (Char.uppercase_ascii name.[0])
    ^ String.sub name 1 (String.length name - 1)

(* The library a module belongs to: the [name] of the nearest ancestor dune file that
   declares one. Good enough for a reading map, and it stays correct because the same
   dune files drive the build. *)
let rec library_of directory =
  let dune = Filename.concat directory "dune" in
  if Sys.file_exists dune then library_in (read_file dune)
  else
    let parent = Filename.dirname directory in
    if String.equal parent directory then "" else library_of parent

and library_in text =
  let needle = "(name " in
  let rec find index =
    if index + String.length needle > String.length text then None
    else if String.sub text index (String.length needle) = needle then
      let start = index + String.length needle in
      match String.index_from_opt text start ')' with
      | None -> None
      | Some stop -> Some (String.sub text start (stop - start) |> trim)
    else find (index + 1)
  in
  match find 0 with Some name -> name | None -> ""

type row = { module_name : string; library : string; purpose : string; path : string }

let rows root =
  interface_files root |> List.sort String.compare
  |> List.map (fun path ->
      let base = Filename.remove_extension (Filename.basename path) in
      {
        module_name = capitalize base;
        library = library_of (Filename.dirname path);
        purpose = purpose (read_file path);
        path;
      })

(* A reviewer reads the tests next, so the map lists where they are. The purpose is the
   first comment line, when the file has one. *)
let rec test_directories directory =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.fold_left
        (fun found name ->
          if excluded name then found
          else
            let path = Filename.concat directory name in
            if Sys.is_directory path then
              let nested = test_directories path in
              if Filename.basename path = "test" then (path :: nested) @ found
              else nested @ found
            else found)
        [] entries

let find_substring haystack needle =
  let length = String.length haystack and width = String.length needle in
  let rec loop index =
    if index + width > length then None
    else if String.sub haystack index width = needle then Some index
    else loop (index + 1)
  in
  loop 0

let first_comment_line text =
  match find_substring text "(*" with
  | None -> ""
  | Some at ->
      let start = at + 2 in
      let stop =
        match String.index_from_opt text start '\n' with
        | Some stop -> stop
        | None -> String.length text
      in
      let raw = trim (String.sub text start (stop - start)) in
      let raw =
        if String.length raw > 0 && raw.[0] = '*' then
          trim (String.sub raw 1 (String.length raw - 1))
        else raw
      in
      let length = String.length raw in
      if length >= 2 && String.sub raw (length - 2) 2 = "*)" then
        trim (String.sub raw 0 (length - 2))
      else raw

let test_files directory =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.to_list entries
      |> List.filter (fun name ->
          Filename.check_suffix name ".ml" || Filename.check_suffix name ".sh")
      |> List.sort String.compare
      |> List.map (fun name -> Filename.concat directory name)

let tests roots =
  let directories =
    List.concat_map
      (fun root ->
        let direct =
          if String.equal (Filename.basename root) "test" then [ root ]
          else
            let candidate = Filename.concat root "test" in
            if Sys.file_exists candidate then [ candidate ] else []
        in
        direct @ test_directories root)
      roots
    |> List.sort_uniq String.compare
  in
  List.concat_map
    (fun directory ->
      List.map
        (fun path -> (directory, path, first_comment_line (read_file path)))
        (test_files directory))
    directories

let render_tests tests =
  let line cells = "| " ^ String.concat " | " cells ^ " |" in
  let table =
    line [ "Directory"; "Test"; "Purpose (first comment line)" ]
    :: line [ "---"; "---"; "---" ]
    :: List.map
         (fun (directory, path, purpose) ->
           line [ directory; Filename.basename path; purpose ])
         tests
  in
  [
    "";
    "## Tests";
    "";
    "The suites a reviewer reads; each case is named after the behavior it pins.";
    "";
  ]
  @ table

let render rows tests =
  let sorted =
    List.sort
      (fun left right ->
        match String.compare left.library right.library with
        | 0 -> String.compare left.module_name right.module_name
        | order -> order)
      rows
  in
  let line cells = "| " ^ String.concat " | " cells ^ " |" in
  let table =
    line [ "Library"; "Module"; "Purpose (first doc line)"; "Source" ]
    :: line [ "---"; "---"; "---"; "---" ]
    :: List.map
         (fun row ->
           let purpose =
             if String.equal row.purpose "" then "(no doc comment)" else row.purpose
           in
           line [ row.library; row.module_name; purpose; row.path ])
         sorted
  in
  String.concat "\n"
    ([
       "# Module map";
       "";
       "Generated by `make module-map` from the first line of each interface's doc";
       "comment; verified by `make module-map-check`. Do not edit by hand. Modules";
       "without an `.mli` (DTOs and derived domain records) are omitted: their surface";
       "is derived, and the doc comment is the reading interface.";
       "";
     ]
    @ table @ render_tests tests)
  ^ "\n"

(* A stale map names the lines that differ, so a failure on a machine whose tree differs
   from the author's (CI, a fresh clone) says what to look at. *)
let report_difference ~committed ~expected =
  let lines text = String.split_on_char '\n' text in
  let missing_from left right =
    List.filter (fun line -> not (List.mem line right)) left
  in
  let committed = lines committed and expected = lines expected in
  List.iter (Printf.eprintf "- %s\n") (missing_from committed expected);
  List.iter (Printf.eprintf "+ %s\n") (missing_from expected committed)

let () =
  let check = ref None in
  let update = ref None in
  let options =
    [
      ( "--check",
        Arg.String (fun path -> check := Some path),
        "Exit non-zero if FILE is not the current map" );
      ( "--update",
        Arg.String (fun path -> update := Some path),
        "Write the current map to FILE" );
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "module_map [--check FILE | --update FILE]";
  let rows = List.concat_map rows [ "lib"; "orest-web"; "support" ] in
  let tests = tests [ "test"; "orest-web"; "support" ] in
  let expected = render rows tests in
  match (!check, !update) with
  | Some path, _ ->
      if Sys.file_exists path && read_file path = expected then
        Printf.printf "module map matches %s (%d modules, %d test files)\n" path
          (List.length rows) (List.length tests)
      else begin
        Printf.eprintf
          "module map %s is stale; run `make module-map-baseline` to regenerate it\n"
          path;
        report_difference
          ~committed:(if Sys.file_exists path then read_file path else "")
          ~expected;
        exit 1
      end
  | None, Some path -> write_file path expected
  | None, None -> print_string expected

(* Source hygiene checks for the escape hatches that make a plausible change wrong.

   The compiler and the other checks catch types, contract drift, naming, and
   architecture. This check catches the moves that are easy to write and hard to spot
   in review: swallowing an invariant with [Obj.magic] or [assert false], raising
   [failwith] on a reachable path, silencing a warning, leaving a [TODO], and skipping
   a test. A line may opt out with a [hygiene: allow] comment on it or the line above,
   so a deliberate exception is visible in review instead of invisible to the check. *)

let read_file path =
  let channel = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let contains_substring haystack needle =
  let length = String.length haystack and width = String.length needle in
  let rec loop index =
    if index + width > length then false
    else if String.sub haystack index width = needle then true
    else loop (index + 1)
  in
  loop 0

(* A standalone token, so [TODO] inside an identifier or a URL does not match. *)
let contains_token line token =
  let length = String.length line and width = String.length token in
  let is_word = function
    | 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' -> true
    | _ -> false
  in
  let rec loop index =
    if index + width > length then false
    else if
      String.sub line index width = token
      && (index = 0 || not (is_word line.[index - 1]))
      && (index + width = length || not (is_word line.[index + width]))
    then true
    else loop (index + 1)
  in
  loop 0

let excluded name =
  String.starts_with ~prefix:"_build" name
  || name = "node_modules" || name = ".git"
  || (String.length name > 0 && name.[0] = '.')

let rec source_files directory =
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
              else if Filename.basename path = "testing" then files
              else source_files path @ files
            else if Filename.check_suffix name ".ml" || Filename.check_suffix name ".mli"
            then path :: files
            else files)
        [] entries

let rec test_files directory =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.fold_left
        (fun files name ->
          if excluded name then files
          else
            let path = Filename.concat directory name in
            if Sys.is_directory path then test_files path @ files
            else if Filename.check_suffix name ".ml" && contains_substring name "test" then
              path :: files
            else files)
        [] entries

let is_allowed recent line =
  contains_substring line "hygiene: allow"
  || List.exists (fun previous -> contains_substring previous "hygiene: allow") recent

let scan_source path =
  let recent = ref [] in
  let add_problem problems line message =
    Printf.sprintf "%s:%d: %s" path line message :: problems
  in
  let problems = ref [] in
  String.split_on_char '\n' (read_file path)
  |> List.iteri (fun index line ->
         let line_number = index + 1 in
         if contains_substring line "Obj.magic" then
           problems :=
             add_problem !problems line_number
               "Obj.magic erases the type; use an explicit conversion";
         if contains_substring line "assert false" then
           problems :=
             add_problem !problems line_number
               "assert false is a reachable failure; return an error or match";
         if contains_substring line "failwith" && not (is_allowed !recent line) then
           problems :=
             add_problem !problems line_number
               "failwith on a reachable path; return an error (or add `hygiene: allow`)";
         if contains_substring line "[@warning \"-" then
           problems :=
             add_problem !problems line_number "a warning is suppressed; fix it instead";
         List.iter
           (fun token ->
             if contains_token line token then
               problems :=
                 add_problem !problems line_number
                   (Printf.sprintf "unresolved %s" token))
           [ "TODO"; "FIXME"; "XXX" ];
         recent := (line :: !recent) |> List.filteri (fun i _ -> i < 3));
  List.rev !problems

let scan_tests path =
  let problems = ref [] in
  String.split_on_char '\n' (read_file path)
  |> List.iteri (fun index line ->
         if contains_substring line "~skip" then
           problems :=
             Printf.sprintf "%s:%d: a skipped test is a silent gap" path (index + 1)
             :: !problems);
  List.rev !problems

let has_mli path =
  let candidate = Filename.remove_extension path ^ ".mli" in
  Sys.file_exists candidate

let () =
  let roots = [ "lib"; "orest-web"; "support"; "bin" ] in
  let problems =
    List.concat_map
      (fun root ->
        List.concat_map
          (fun path ->
            let source = scan_source path in
            let controller =
              if Filename.check_suffix path "_controller.ml" && not (has_mli path) then
                [ Printf.sprintf "%s: a controller must have an .mli" path ]
              else []
            in
            source @ controller)
          (List.sort String.compare (source_files root))
        @ List.concat_map scan_tests (List.sort String.compare (test_files root)))
      roots
  in
  match problems with
  | [] -> print_endline "source hygiene holds"
  | problems ->
      List.iter (fun message -> Printf.eprintf "%s\n" message) problems;
      Printf.eprintf "%d hygiene problem(s)\n" (List.length problems);
      exit 1

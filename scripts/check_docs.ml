(* Check the documentation graph.

   Odoc verifies the reference for OCaml comments, but nothing verified the Markdown:
   a relative link could point at a moved file, and a page could be linked from nowhere
   and never found. This checks both: every relative `.md` link resolves to a file that
   exists, and every page under `docs/` is reachable from at least one other page. *)

let read_file path =
  let channel = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let excluded name =
  String.starts_with ~prefix:"_build" name
  || name = "node_modules" || name = ".git" || name = "_opam"
  || (String.length name > 0 && name.[0] = '.')

let rec markdown_files directory =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.fold_left
        (fun files name ->
          if excluded name then files
          else
            let path = Filename.concat directory name in
            if Sys.is_directory path then markdown_files path @ files
            else if Filename.check_suffix name ".md" then path :: files
            else files)
        [] entries

(* Lexical [./] and [../] resolution, so a link is compared as a path even when the file
   does not exist. *)
let normalize path =
  let rec go acc = function
    | [] -> List.rev acc
    | "." :: rest -> go acc rest
    | ".." :: rest -> ( match acc with _ :: tail -> go tail rest | [] -> go acc rest)
    | part :: rest -> go (part :: acc) rest
  in
  String.concat "/" (go [] (String.split_on_char '/' path))

(* Every [](target)] in the text, up to the closing parenthesis. A title after a space is
   dropped, and anchors are dropped before resolution. *)
let links text =
  let length = String.length text in
  let rec find from =
    if from + 2 > length then None
    else if text.[from] = ']' && text.[from + 1] = '(' then Some (from + 2)
    else find (from + 1)
  in
  let rec collect acc from =
    match find from with
    | None -> List.rev acc
    | Some start -> (
        let stop =
          let rec scan index =
            if index >= length then length
            else if text.[index] = ')' then index
            else scan (index + 1)
          in
          scan start
        in
        let raw = String.sub text start (stop - start) in
        let target =
          match String.index_opt raw '#' with
          | Some at -> String.sub raw 0 at
          | None -> raw
        in
        let target =
          match String.index_opt target ' ' with
          | Some at -> String.sub target 0 at
          | None -> target
        in
        collect (target :: acc) (stop + 1))
  in
  collect [] 0

let is_external target =
  String.equal target ""
  || String.starts_with ~prefix:"http://" target
  || String.starts_with ~prefix:"https://" target
  || String.starts_with ~prefix:"mailto:" target

let () =
  let roots = [ "README.md"; "AGENTS.md"; ".github"; "docs" ] in
  let sources =
    List.concat_map
      (fun root ->
        if Filename.check_suffix root ".md" then [ root ] else markdown_files root)
      roots
  in
  let documents = markdown_files "docs" in
  let linked = Hashtbl.create 256 in
  let broken = ref [] in
  List.iter
    (fun source ->
      let directory = Filename.dirname source in
      List.iter
        (fun target ->
          if not (is_external target) then begin
            let resolved = normalize (Filename.concat directory target) in
            Hashtbl.replace linked resolved ();
            if Filename.check_suffix resolved ".md" && not (Sys.file_exists resolved)
            then broken := Printf.sprintf "%s -> %s" source target :: !broken
          end)
        (links (read_file source)))
    sources;
  let orphans =
    List.filter
      (fun document -> not (Hashtbl.mem linked (normalize document)))
      documents
  in
  let broken = List.rev !broken in
  let orphans = List.sort String.compare orphans in
  match (broken, orphans) with
  | [], [] ->
      Printf.printf "documentation graph holds (%d pages, %d links)\n"
        (List.length documents)
        (Hashtbl.length linked)
  | _ ->
      List.iter (fun link -> Printf.eprintf "broken link: %s\n" link) broken;
      List.iter (fun page -> Printf.eprintf "unreachable page: %s\n" page) orphans;
      Printf.eprintf "%d broken link(s), %d unreachable page(s)\n"
        (List.length broken) (List.length orphans);
      exit 1

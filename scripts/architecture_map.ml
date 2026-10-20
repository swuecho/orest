(* Generate the library and executable dependency map from the dune files.

   The README's prose map is hand-maintained and rots; this one is derived from the same
   `(libraries ...)` fields the build uses, so a reader can trust it. `--check FILE`
   verifies the committed copy, the same way the route index is verified. *)

type sexp = Atom of string | List of sexp list

let parse text =
  let tokens = ref [] in
  let buffer = Buffer.create 32 in
  let flush () =
    if Buffer.length buffer > 0 then begin
      tokens := Buffer.contents buffer :: !tokens;
      Buffer.clear buffer
    end
  in
  let length = String.length text in
  let index = ref 0 in
  while !index < length do
    match text.[!index] with
    | ';' ->
        flush ();
        while !index < length && text.[!index] <> '\n' do
          incr index
        done
    | '(' | ')' ->
        flush ();
        tokens := String.make 1 text.[!index] :: !tokens;
        incr index
    | ' ' | '\t' | '\n' | '\r' ->
        flush ();
        incr index
    | '"' ->
        flush ();
        incr index;
        let value = Buffer.create 16 in
        while !index < length && text.[!index] <> '"' do
          if text.[!index] = '\\' && !index + 1 < length then begin
            Buffer.add_char value text.[!index + 1];
            index := !index + 2
          end
          else begin
            Buffer.add_char value text.[!index];
            incr index
          end
        done;
        incr index;
        tokens := ("\"" ^ Buffer.contents value) :: !tokens
    | character ->
        Buffer.add_char buffer character;
        incr index
  done;
  flush ();
  let remaining = ref (List.rev !tokens) in
  let rec form () =
    match !remaining with
    | [] -> failwith "unexpected end of dune file"
    | "(" :: rest ->
        remaining := rest;
        let items = ref [] in
        let rec loop () =
          match !remaining with
          | ")" :: rest ->
              remaining := rest;
              List.rev !items
          | [] -> failwith "unclosed parenthesis in dune file"
          | _ ->
              let item = form () in
              items := item :: !items;
              loop ()
        in
        List (loop ())
    | ")" :: _ -> failwith "unexpected ) in dune file"
    | atom :: rest ->
        remaining := rest;
        Atom atom
  in
  let rec all acc =
    match !remaining with [] -> List.rev acc | _ -> all (form () :: acc)
  in
  all []

let stanza_fields = function
  | List (Atom kind :: fields) -> (kind, fields)
  | _ -> ("", [])

let atom = function Atom value -> Some value | List _ -> None

let field name fields =
  List.find_map
    (function List (Atom key :: values) when key = name -> Some values | _ -> None)
    fields

let atoms = function None -> [] | Some values -> List.filter_map atom values

type entry = {
  kind : string;
  names : string list;
  public_name : string option;
  libraries : string list;
  directory : string;
}

let entries_of_dune directory text =
  List.filter_map
    (fun stanza ->
      let kind, fields = stanza_fields stanza in
      if kind <> "library" && kind <> "executable" && kind <> "executables" then None
      else
        let names =
          match atoms (field "names" fields) with
          | [] -> atoms (field "name" fields)
          | names -> names
        in
        if names = [] then None
        else
          Some
            {
              kind = (if kind = "library" then "library" else "executable");
              names;
              public_name = List.nth_opt (atoms (field "public_name" fields)) 0;
              libraries = atoms (field "libraries" fields);
              directory;
            })
    (parse text)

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

let rec dune_files directory =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.fold_left
        (fun files name ->
          if
            String.starts_with ~prefix:"_build" name
            (* A local OPAM switch contains dependency dune files and bin/dune,
               which is an executable, not a project build definition. *)
            || name = "_opam"
            || name = "node_modules" || name = ".git"
            || (String.length name > 0 && name.[0] = '.')
          then files
          else
            let path = Filename.concat directory name in
            if Sys.is_directory path then dune_files path @ files
            else if name = "dune" then path :: files
            else files)
        [] entries

let sort_entries entries =
  List.sort
    (fun left right ->
      match compare (List.hd left.names) (List.hd right.names) with
      | 0 -> String.compare left.directory right.directory
      | order -> order)
    entries

let display_directory directory =
  if String.starts_with ~prefix:"./" directory then
    String.sub directory 2 (String.length directory - 2)
  else directory

(* Prescriptive layer rules. `--check` proves the committed map is current; these make
   the direction of each edge explicit, so a silently added dependency fails with a
   reason instead of only making the map stale. Internal libraries may depend on the
   reusable framework and on the layer below them; they may not reach sideways into
   delivery or persistence. *)
type zone =
  | Domain
  | Ports
  | Application
  | Infrastructure
  | Web
  | Api
  | Framework
  | Support
  | Other

let strip_dot directory =
  if String.starts_with ~prefix:"./" directory then
    String.sub directory 2 (String.length directory - 2)
  else directory

let zone_of directory =
  let directory = strip_dot directory in
  let under prefix =
    String.equal directory prefix || String.starts_with ~prefix:(prefix ^ "/") directory
  in
  if under "lib/domain" then Domain
  else if under "lib/ports" then Ports
  else if under "lib/application" then Application
  else if under "lib/infrastructure" then Infrastructure
  else if under "lib/web" then Web
  else if under "lib/api" then Api
  else if under "orest-web" then Framework
  else if under "support" then Support
  else Other

(* The application libraries a reusable framework or support library must never
   import. *)
let application_libraries =
  [
    "orest_domain";
    "orest_ports";
    "orest_application";
    "orest_infrastructure";
    "orest_config";
    "orest_app";
    "orest_api";
    "orest_account_web";
    "orest_registry_web";
    "orest_workspace_web";
  ]

let allowed_project_deps = function
  | Domain -> Some [ "openapi"; "app_kernel"; "validation_support"; "dto_support" ]
  | Ports -> Some [ "orest_domain"; "app_kernel"; "validation_support" ]
  | Application ->
      Some [ "app_kernel"; "orest_domain"; "orest_ports"; "validation_support" ]
  | Infrastructure ->
      Some
        [
          "app_kernel";
          "orest_domain";
          "orest_ports";
          "postgres_support";
          "jwt_support";
          "argon2_support";
          "validation_support";
          "lifecycle_support";
        ]
  | Web ->
      Some
        [
          "app_kernel";
          "orest_web";
          "orest_web_runtime";
          "orest_api";
          "orest_domain";
          "orest_application";
          "validation_support";
          "openapi";
          "dto_support";
        ]
  | Api ->
      Some
        [
          "app_kernel";
          "orest_web";
          "orest_domain";
          "orest_application";
          "validation_support";
          "openapi";
          "dto_support";
        ]
  | Framework | Support | Other -> None

(* A dependency may be written by a library's public name ([orest-web]) as well as its
   internal one ([orest_web]); the starter example uses public names so it can be copied
   out of the repository. Both resolve to the internal name, so the graph and the layer
   rules see the same edge. *)
let canonical_name entries =
  let aliases =
    List.filter_map
      (fun entry ->
        match (entry.kind, entry.public_name, entry.names) with
        | "library", Some public_name, name :: _ -> Some (public_name, name)
        | _ -> None)
      entries
  in
  fun dep -> Option.value (List.assoc_opt dep aliases) ~default:dep

(* External libraries a library must never list. The framework core runs endpoints over
   [Http] values only, so any server interpreter can serve it; Dream belongs to
   [orest_web_runtime] alone, and [orest_api], the client, and its transport types stay
   linkable by a client (docs/decisions/0004). *)
let forbidden_external_deps =
  [
    ("orest_web", [ "dream" ]);
    ("orest_api", [ "dream" ]);
    ("orest_web_client", [ "dream" ]);
    ("api_client", [ "dream" ]);
  ]

let external_violations entry =
  List.concat_map
    (fun name ->
      match List.assoc_opt name forbidden_external_deps with
      | None -> []
      | Some forbidden ->
          List.filter (fun dep -> List.mem dep forbidden) entry.libraries)
    entry.names

let rule_violations entries =
  let canonical = canonical_name entries in
  let library_names =
    List.concat_map
      (fun entry -> entry.names)
      (List.filter (fun entry -> entry.kind = "library") entries)
  in
  let is_project name = List.mem name library_names in
  let violations = ref [] in
  List.iter
    (fun entry ->
      let deps = List.filter is_project (List.map canonical entry.libraries) in
      let zone = zone_of entry.directory in
      let bad =
        (match allowed_project_deps zone with
          | Some allowed -> List.filter (fun dep -> not (List.mem dep allowed)) deps
          | None ->
              if zone = Framework || zone = Support then
                List.filter (fun dep -> List.mem dep application_libraries) deps
              else [])
        @ external_violations entry
      in
      List.iter
        (fun dep ->
          violations :=
            Printf.sprintf "%s (%s) must not depend on %s"
              (String.concat ", " entry.names)
              (display_directory entry.directory)
              dep
            :: !violations)
        bad)
    entries;
  List.rev !violations

let render entries =
  let libraries =
    List.filter (fun entry -> entry.kind = "library") entries |> sort_entries
  in
  let executables =
    List.filter (fun entry -> entry.kind = "executable") entries |> sort_entries
  in
  let library_names = List.concat_map (fun entry -> entry.names) libraries in
  let is_project name = List.mem name library_names in
  let canonical = canonical_name entries in
  let project_deps entry =
    List.filter is_project (List.map canonical entry.libraries)
  in
  let line cells = "| " ^ String.concat " | " cells ^ " |" in
  let table headers rows =
    let separator = List.map (fun _ -> "---") headers in
    String.concat "\n" (line headers :: line separator :: List.map line rows)
  in
  let library_rows =
    List.map
      (fun entry ->
        [
          String.concat ", " entry.names;
          Option.value entry.public_name ~default:"";
          display_directory entry.directory;
          String.concat ", " (project_deps entry);
        ])
      libraries
  in
  let executable_rows =
    List.map
      (fun entry ->
        [
          String.concat ", " entry.names;
          display_directory entry.directory;
          String.concat ", " (project_deps entry);
        ])
      executables
  in
  let edges =
    List.concat_map
      (fun entry ->
        List.map
          (fun name ->
            List.map
              (fun library -> Printf.sprintf "  %s --> %s" library name)
              (project_deps entry))
          entry.names
        |> List.concat)
      libraries
    |> List.sort_uniq String.compare
  in
  String.concat "\n"
    [
      "# Architecture map";
      "";
      "Generated by `make architecture` from the `(libraries ...)` fields in the dune";
      "files; verified by `make architecture-check`. Do not edit by hand. Edges in the";
      "graph are project libraries only; external dependencies are omitted.";
      "";
      "## Libraries";
      "";
      table [ "Library"; "Public name"; "Location"; "Depends on" ] library_rows;
      "";
      "## Executables";
      "";
      table [ "Executable"; "Location"; "Depends on" ] executable_rows;
      "";
      "## Dependency graph";
      "";
      "```mermaid";
      "graph LR";
      String.concat "\n" edges;
      "```";
    ]
  ^ "\n"

let () =
  let check = ref None in
  let update = ref None in
  let rules = ref false in
  let root = ref "." in
  let options =
    [
      ( "--check",
        Arg.String (fun path -> check := Some path),
        "Exit non-zero if FILE is not the current map" );
      ( "--update",
        Arg.String (fun path -> update := Some path),
        "Write the current map to FILE" );
      ( "--rules",
        Arg.Set rules,
        "Exit non-zero if a library depends on a forbidden layer" );
      ("--root", Arg.Set_string root, "Source root (default: .)");
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "architecture_map [--check FILE | --update FILE | --rules]";
  let entries =
    List.concat_map
      (fun file -> entries_of_dune (Filename.dirname file) (read_file file))
      (List.sort String.compare (dune_files !root))
  in
  if !rules then (
    match rule_violations entries with
    | [] -> Printf.printf "architecture rules hold (%d entries)\n" (List.length entries)
    | violations ->
        List.iter (fun message -> Printf.eprintf "%s\n" message) violations;
        Printf.eprintf "%d architecture rule(s) violated\n" (List.length violations);
        exit 1)
  else
    let expected = render entries in
    match (!check, !update) with
    | Some path, _ ->
        if Sys.file_exists path && read_file path = expected then
          Printf.printf "architecture map matches %s (%d entries)\n" path
            (List.length entries)
        else begin
          Printf.eprintf
            "architecture map %s is stale; run `make architecture-baseline` to \
             regenerate it\n"
            path;
          exit 1
        end
    | None, Some path -> write_file path expected
    | None, None -> print_string expected

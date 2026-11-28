(* Reconstruct the handler -> service -> port -> adapter -> SQL chain for an operation.

   The chain is already written down by convention: the endpoint builder names its
   handler, the handler calls [service.<method>], the controller's [endpoints] signature
   names the service module, the service's [create] signature names the ports it needs,
   each port is implemented by the infrastructure module whose `.mli` returns its type,
   the adapter names the [Queries.*] it runs, and each query name is a [`-- name:`] in
   a [db/queries/*.sql] file (or a [~name:] in [lib/infrastructure/queries_by_hand.ml]). This reads those conventions back, following the service's local
   helpers so the port methods (and therefore the queries) are the ones the operation
   actually reaches. `--check` verifies the conventions so a rename fails the build
   rather than printing a wrong chain. See docs/decisions/0002-handler-to-sql-trace.md. *)

let is_ident_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '\'' -> true
  | _ -> false

let is_lower_ident_char = function
  | 'a' .. 'z' | '0' .. '9' | '_' | '\'' -> true
  | _ -> false

let line_of_offset text offset =
  let line = ref 1 in
  for index = 0 to min (offset - 1) (String.length text - 1) do
    if text.[index] = '\n' then incr line
  done;
  !line

let lines_of text = String.split_on_char '\n' text

let indentation line =
  let count = ref 0 in
  while !count < String.length line && line.[!count] = ' ' do
    incr count
  done;
  !count

let starts_with_let line =
  let trimmed = String.trim line in
  String.starts_with ~prefix:"let " trimmed || String.starts_with ~prefix:"and " trimmed

(* Every [let <name>] binding in the text, with the 1-based line it starts on. *)
let let_bindings text =
  let bindings = ref [] in
  List.iteri
    (fun index line ->
      let rec scan from =
        match Orest_web_tools.Files.find_substring_from line "let " from with
        | None -> ()
        | Some at ->
            let after = at + 4 in
            let stop = ref after in
            while !stop < String.length line && is_ident_char line.[!stop] do
              incr stop
            done;
            let name = String.sub line after (!stop - after) in
            if String.length name > 0 then bindings := (name, index + 1) :: !bindings;
            scan (at + 1)
      in
      scan 0)
    (lines_of text);
  List.rev !bindings

let last_occurrence text needle before =
  let width = String.length needle in
  let rec loop index best =
    if index + width > before then best
    else if String.sub text index width = needle then loop (index + 1) (Some index)
    else loop (index + 1) best
  in
  loop 0 None

let last_word_offset text name limit =
  let length = String.length text and width = String.length name in
  let is_boundary index =
    index < 0 || index >= length || not (is_ident_char text.[index])
  in
  let rec loop index best =
    if index + width > limit then best
    else if
      String.sub text index width = name
      && is_boundary (index - 1)
      && is_boundary (index + width)
    then loop (index + 1) (Some index)
    else loop (index + 1) best
  in
  loop 0 None

let contains_word text name = last_word_offset text name (String.length text) <> None

(* The body of the binding that starts on [definition_line]: every following line until a
   [let]/[and] at the same or shallower indentation. *)
let binding_body text definition_line =
  let lines = Array.of_list (lines_of text) in
  let base = indentation lines.(definition_line - 1) in
  let buffer = Buffer.create 256 in
  let index = ref (definition_line - 1) in
  let stop = ref false in
  while (not !stop) && !index < Array.length lines do
    let line = lines.(!index) in
    if !index > definition_line - 1 && indentation line <= base && starts_with_let line
    then stop := true
    else begin
      Buffer.add_string buffer line;
      Buffer.add_char buffer '\n';
      incr index
    end
  done;
  Buffer.contents buffer

(* The endpoint builders. *)
let builder_prefixes = [ "Endpoint.defer" ]

let nearest_builder text limit =
  List.fold_left
    (fun best prefix ->
      match last_occurrence text prefix limit with
      | Some at -> (
          match best with Some current when current >= at -> best | _ -> Some at)
      | None -> best)
    None builder_prefixes

let is_space c = c = ' ' || c = '\n' || c = '\t' || c = '\r'

let rec skip_spaces text at =
  if at < String.length text && is_space text.[at] then skip_spaces text (at + 1)
  else at

(* A labelled argument is one word ([~auth], [~auth:actor]) unless its value is
   parenthesized, in which case the group is skipped with it. *)
let rec skip_labels text at =
  let at = skip_spaces text at in
  if at < String.length text && text.[at] = '~' then
    let rec word at =
      if at < String.length text && (not (is_space text.[at])) && text.[at] <> '(' then
        word (at + 1)
      else at
    in
    let after = word at in
    if after < String.length text && text.[after] = '(' then
      skip_labels text (skip_group text after)
    else skip_labels text after
  else at

(* The end of the parenthesized group starting at [at], skipping string literals. *)
and skip_group text at =
  let length = String.length text in
  let rec loop at depth =
    if at >= length then length
    else
      match text.[at] with
      | '"' ->
          let rec close at =
            if at >= length then length
            else if text.[at] = '\\' then close (at + 2)
            else if text.[at] = '"' then at + 1
            else close (at + 1)
          in
          loop (close (at + 1)) depth
      | '(' -> loop (at + 1) (depth + 1)
      | ')' -> if depth = 1 then at + 1 else loop (at + 1) (depth - 1)
      | _ -> loop (at + 1) depth
  in
  loop at 0

(* [Endpoint.defer ~auth (<spec>) <handler>]: the handler is the first positional
   argument after the spec, which is either written inline or named by an API module's
   [<name> ()] call. *)
let handler_after_spec text call =
  let after_builder = ref (call + String.length "Endpoint.defer") in
  while !after_builder < String.length text && is_ident_char text.[!after_builder] do
    incr after_builder
  done;
  let spec = skip_labels text !after_builder in
  if spec >= String.length text || text.[spec] <> '(' then None
  else
    let at = skip_labels text (skip_group text spec) in
    let stop = ref at in
    while !stop < String.length text && is_ident_char text.[!stop] do
      incr stop
    done;
    let name = String.sub text at (!stop - at) in
    if String.equal name "" then None
    else
      List.fold_left
        (fun best (binding, line) ->
          if String.equal binding name && line <= line_of_offset text call then
            match best with
            | Some (_, _, best_line) when best_line > line -> best
            | _ -> Some (name, at, line)
          else best)
        None (let_bindings text)

(* The [Endpoint.defer] call that passes the spec at [offset]. *)
let handler_for_spec text offset =
  match nearest_builder text offset with
  | None -> None
  | Some call -> handler_after_spec text call

(* [<receiver>.<method>] calls in the text. *)
let calls_of text receiver =
  let needle = receiver ^ "." in
  let methods = ref [] in
  let rec scan from =
    match Orest_web_tools.Files.find_substring_from text needle from with
    | None -> ()
    | Some at ->
        let boundary = at - 1 >= 0 && is_ident_char text.[at - 1] in
        let start = at + String.length needle in
        let stop = ref start in
        while !stop < String.length text && is_lower_ident_char text.[!stop] do
          incr stop
        done;
        let name = String.sub text start (!stop - start) in
        if (not boundary) && String.length name > 0 then methods := name :: !methods;
        scan (at + 1)
  in
  scan 0;
  List.rev !methods |> List.sort_uniq String.compare

(* A controller calls its service's functions by module: [Workspace_service.get_team
   service ...]. *)
let service_methods ~service_module text = calls_of text service_module

(* [<bundle>.<field>.<method>] calls in a unit of work, where the bundle is a
   [Repository_set]. The trace expands the set into its domain ports so the chain still
   ends at the adapter that runs the query. *)
let repository_set_fields =
  [
    ("accounts", "Account_port");
    ("entries", "Entry_port");
    ("workspace", "Workspace_port");
    ("api_keys", "Api_key_port");
  ]

let bundle_calls text bundle =
  let calls = ref [] in
  List.iter
    (fun (field, port) ->
      let needle = bundle ^ "." ^ field ^ "." in
      let rec scan from =
        match Orest_web_tools.Files.find_substring_from text needle from with
        | None -> ()
        | Some at ->
            let start = at + String.length needle in
            let stop = ref start in
            while !stop < String.length text && is_ident_char text.[!stop] do
              incr stop
            done;
            if !stop > start then
              calls := (port, String.sub text start (!stop - start)) :: !calls;
            scan (start + 1)
      in
      scan 0)
    repository_set_fields;
  !calls

(* The dependency record [type t = { ... }] of a service: each field names a port. *)
let create_signature text =
  match Orest_web_tools.Files.find_substring_from text "type t = {" 0 with
  | None -> ""
  | Some start -> (
      match Orest_web_tools.Files.find_substring_from text "}" start with
      | None -> String.sub text start (String.length text - start)
      | Some stop -> String.sub text start (stop - start))

let port_bindings signature =
  let bindings = ref [] in
  let rec scan from =
    match Orest_web_tools.Files.find_substring_from signature ": " from with
    | None -> ()
    | Some at ->
        let stop = ref at in
        while !stop > 0 && signature.[!stop - 1] = ' ' do
          decr stop
        done;
        let finish = !stop in
        let start = ref finish in
        while !start > 0 && is_lower_ident_char signature.[!start - 1] do
          decr start
        done;
        let name = String.sub signature !start (finish - !start) in
        let module_start = at + 2 in
        let module_stop = ref module_start in
        while
          !module_stop < String.length signature
          && is_ident_char signature.[!module_stop]
        do
          incr module_stop
        done;
        let module_name =
          String.sub signature module_start (!module_stop - module_start)
        in
        if
          String.length name > 0
          && String.length module_name > 0
          && module_name.[0] >= 'A'
          && module_name.[0] <= 'Z'
        then bindings := (name, module_name) :: !bindings;
        scan (at + 2)
  in
  scan 0;
  List.rev !bindings |> List.sort_uniq compare

(* Follow the service's local helpers from the called methods, collecting the port
   methods actually reached. Bounded by [visited]. *)
let service_closure text seeds =
  let bindings = let_bindings text in
  let body_of name = Option.map (binding_body text) (List.assoc_opt name bindings) in
  let ports = port_bindings (create_signature text) in
  let visited = Hashtbl.create 16 in
  let port_methods = ref [] in
  let queue = Queue.create () in
  List.iter (fun seed -> Queue.add seed queue) seeds;
  while not (Queue.is_empty queue) do
    let name = Queue.pop queue in
    if not (Hashtbl.mem visited name) then begin
      Hashtbl.add visited name ();
      match body_of name with
      | None -> ()
      | Some body ->
          List.iter
            (fun (binding, _) ->
              if (not (String.equal binding name)) && contains_word body binding then
                Queue.add binding queue)
            bindings;
          List.iter
            (fun (parameter, module_name) ->
              if String.equal module_name "Repository_set" then
                List.iter
                  (fun (port, method_) ->
                    port_methods := (port, method_) :: !port_methods)
                  (bundle_calls body parameter)
              else
                List.iter
                  (fun method_ ->
                    port_methods := (module_name, method_) :: !port_methods)
                  (calls_of body parameter))
            ports
    end
  done;
  List.sort_uniq compare !port_methods

let files_with_suffix directory suffix =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.to_list entries
      |> List.filter (fun name -> Filename.check_suffix name suffix)
      |> List.sort String.compare
      |> List.map (fun name -> Filename.concat directory name)

let lower_module module_name = String.lowercase_ascii module_name ^ ".ml"

let service_file_of module_name =
  Filename.concat "lib/application" (lower_module module_name)

(* A port is types only, so its interface is its whole source. *)
let port_file_of module_name =
  Filename.concat "lib/ports" (lower_module module_name ^ "i")

(* The infrastructure module whose interface returns [<module_name>.t]. The queries live
   in its implementation, so return the [.ml] path. *)
let adapters_of module_name =
  let needle = module_name ^ ".t" in
  files_with_suffix "lib/infrastructure" ".mli"
  |> List.filter (fun path ->
      match
        Orest_web_tools.Files.find_substring_from
          (Orest_web_tools.Files.read_file path)
          needle 0
      with
      | Some _ -> true
      | None -> false)
  |> List.map (fun path -> Filename.remove_extension path ^ ".ml")

(* The statements an adapter runs: [Queries.<name>] from db/queries/*.sql, or
   [Queries_by_hand.<name>] for the few written by hand. A statement is a lowercase
   function; a lowercase name ending in [_row] is a row type, not a statement. *)
let query_names text =
  let names = ref [] in
  let scan_for needle =
    let rec scan from =
      match Orest_web_tools.Files.find_substring_from text needle from with
      | None -> ()
      | Some at ->
          let start = at + String.length needle in
          let stop = ref start in
          while !stop < String.length text && is_ident_char text.[!stop] do
            incr stop
          done;
          let name = String.sub text start (!stop - start) in
          let lowercase =
            String.length name > 0 && name.[0] >= 'a' && name.[0] <= 'z'
          in
          let row_type = String.ends_with ~suffix:"_row" name in
          (* [Queries_by_hand.] also contains [Queries], but not [Queries.]. *)
          if lowercase && not row_type then names := name :: !names;
          scan (at + 1)
    in
    scan 0
  in
  scan_for "Queries.";
  scan_for "Queries_by_hand.";
  List.rev !names |> List.sort_uniq String.compare

(* Each statement's name, with the file it is in: every [-- name:] in the query files
   qb-pg-parse reads (db/queries/*.sql), and every [~name:"..."] in the statements
   written by hand. *)
let hand_written_queries = "lib/infrastructure/queries_by_hand.ml"

let sql_names () =
  let names = ref [] in
  let needle = "-- name: " in
  (let text = Orest_web_tools.Files.read_file hand_written_queries in
   let marker = "~name:\"" in
   let rec scan from =
     match Orest_web_tools.Files.find_substring_from text marker from with
     | None -> ()
     | Some at -> (
         let start = at + String.length marker in
         match String.index_from_opt text start '"' with
         | None -> ()
         | Some stop ->
             names :=
               (String.sub text start (stop - start), hand_written_queries) :: !names;
             scan stop)
   in
   scan 0);
  List.iter
    (fun file ->
      List.iter
        (fun line ->
          match Orest_web_tools.Files.find_substring_from line needle 0 with
          | None -> ()
          | Some at ->
              let start = at + String.length needle in
              let stop = ref start in
              while !stop < String.length line && is_ident_char line.[!stop] do
                incr stop
              done;
              let name = String.sub line start (!stop - start) in
              if String.length name > 0 then names := (name, file) :: !names)
        (lines_of (Orest_web_tools.Files.read_file file)))
    (files_with_suffix "db/queries" ".sql");
  List.rev !names

type chain = {
  operation_id : string;
  meth : string;
  path : string;
  controller : string;
  controller_line : int;
  spec_file : string;
  spec_line : int;
  handler : string;
  handler_line : int;
  service_methods : string list;
  service_module : string;
  service_file : string;
  port_methods : (string * string) list;
  adapters : string list;
  queries : string list;
}

let method_name : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

let operations () =
  App.contracts ()
  |> List.sort (fun (left : Api_contract.operation) (right : Api_contract.operation) ->
      String.compare left.operation_id right.operation_id)

let controller_files () =
  files_with_suffix "lib/web/account" ".ml"
  @ files_with_suffix "lib/web/registry" ".ml"
  @ files_with_suffix "lib/web/workspace" ".ml"
  |> List.filter (fun path -> not (Filename.check_suffix path ".mli"))
  |> List.sort String.compare

let api_files () =
  files_with_suffix "lib/api" "_api.ml"
  |> List.filter (fun path -> not (Filename.check_suffix path ".mli"))
  |> List.sort String.compare

type spec_site = { spec_file : string; spec_line : int; reference : string }

(* The spec declaring [operation_id]: the [let <name> () =] binding of an API module
   that contains its [~operation_id], referenced from a controller as
   [<Module>.<name> ()]. *)
let spec_site operation_id =
  let needle = "~operation_id:\"" ^ operation_id ^ "\"" in
  let rec find = function
    | [] -> None
    | path :: rest -> (
        let text = Orest_web_tools.Files.read_file path in
        match Orest_web_tools.Files.find_substring_from text needle 0 with
        | None -> find rest
        | Some offset ->
            let line = line_of_offset text offset in
            let binding =
              List.fold_left
                (fun best (name, binding_line) ->
                  if binding_line <= line then
                    match best with
                    | Some (_, best_line) when best_line > binding_line -> best
                    | _ -> Some (name, binding_line)
                  else best)
                None (let_bindings text)
            in
            Option.map
              (fun (name, spec_line) ->
                let module_name =
                  String.capitalize_ascii
                    (Filename.remove_extension (Filename.basename path))
                in
                {
                  spec_file = path;
                  spec_line;
                  reference = module_name ^ "." ^ name ^ " ()";
                })
              binding)
  in
  find (api_files ())

let controller_site operation_id =
  match spec_site operation_id with
  | None -> None
  | Some site ->
      let rec find = function
        | [] -> None
        | path :: rest -> (
            let text = Orest_web_tools.Files.read_file path in
            match Orest_web_tools.Files.find_substring_from text site.reference 0 with
            | Some offset -> Some (site, path, text, offset)
            | None -> find rest)
      in
      find (controller_files ())

(* The module at the start of [text] from [start], as far as its identifier runs. *)
let module_at text start =
  let stop = ref start in
  while !stop < String.length text && is_ident_char text.[!stop] do
    incr stop
  done;
  String.sub text start (!stop - start)

(* A controller names its service where it says what its endpoints wait for: either a
   [service : <Module>.t] field of its own record of dependencies, or the second
   parameter of its [(_, <Module>.t) Endpoint.deferred list]. *)
let service_module_of controller_text =
  let find = Orest_web_tools.Files.find_substring_from controller_text in
  match find "service : " 0 with
  | Some at -> module_at controller_text (at + String.length "service : ")
  | None -> (
      match find ".t) Endpoint.deferred list" 0 with
      | None -> ""
      | Some stop ->
          let start = ref stop in
          while !start > 0 && is_ident_char controller_text.[!start - 1] do
            decr start
          done;
          String.sub controller_text !start (stop - !start))

let queries_of port_methods =
  List.concat_map
    (fun (port, method_) ->
      List.concat_map
        (fun adapter ->
          let text = Orest_web_tools.Files.read_file adapter in
          match List.assoc_opt method_ (let_bindings text) with
          | Some line -> query_names (binding_body text line)
          | None -> [])
        (adapters_of port))
    port_methods
  |> List.sort_uniq String.compare

let chain_of (operation : Api_contract.operation) =
  match controller_site operation.operation_id with
  | None -> None
  | Some (site, controller, controller_text, offset) -> (
      match handler_for_spec controller_text offset with
      | None -> None
      | Some (handler, _, handler_line) ->
          let service_module = service_module_of controller_text in
          let direct =
            service_methods ~service_module (binding_body controller_text handler_line)
          in
          let service_file = service_file_of service_module in
          let service_text =
            if Sys.file_exists service_file then
              Orest_web_tools.Files.read_file service_file
            else ""
          in
          let port_methods = service_closure service_text direct in
          let ports = List.map fst port_methods |> List.sort_uniq String.compare in
          let adapters =
            List.concat_map adapters_of ports |> List.sort_uniq String.compare
          in
          Some
            {
              operation_id = operation.operation_id;
              meth = method_name operation.meth;
              path = operation.path;
              controller;
              controller_line = line_of_offset controller_text offset;
              spec_file = site.spec_file;
              spec_line = site.spec_line;
              handler;
              handler_line;
              service_methods = direct;
              service_module;
              service_file;
              port_methods;
              adapters;
              queries = queries_of port_methods;
            })

(* Every [let <name> () =] of an API module is a spec. One that no controller passes to
   [Endpoint.defer] is absent from the contract and from the server without any other
   check noticing, so it is reported here. *)
let unimplemented_specs () =
  let controllers =
    String.concat "\n" (List.map Orest_web_tools.Files.read_file (controller_files ()))
  in
  List.concat_map
    (fun path ->
      let module_name =
        String.capitalize_ascii (Filename.remove_extension (Filename.basename path))
      in
      lines_of (Orest_web_tools.Files.read_file path)
      |> List.filter_map (fun line ->
          if String.starts_with ~prefix:"let " line then
            match String.split_on_char ' ' line with
            | "let" :: name :: "()" :: _ ->
                let reference = module_name ^ "." ^ name ^ " ()" in
                if
                  Orest_web_tools.Files.find_substring_from controllers reference 0
                  = None
                then
                  Some
                    (Printf.sprintf "%s: %s is declared but no controller implements it"
                       path reference)
                else None
            | _ -> None
          else None))
    (api_files ())

let check operations chains =
  let problems = ref [] in
  let add message = problems := message :: !problems in
  List.iter add (unimplemented_specs ());
  let sql = sql_names () in
  if sql = [] then add "no `-- name:` found in db/queries/*.sql";
  let chain_ids = List.map (fun chain -> chain.operation_id) chains in
  let infrastructure = ref 0 in
  List.iter
    (fun (operation : Api_contract.operation) ->
      match controller_site operation.operation_id with
      | None -> incr infrastructure
      | Some _ ->
          if not (List.mem operation.operation_id chain_ids) then
            add
              (Printf.sprintf "%s: no handler found for the declaration"
                 operation.operation_id))
    operations;
  List.iter
    (fun chain ->
      if String.equal chain.service_module "" then
        add
          (Printf.sprintf "%s: no service module in %s" chain.operation_id
             chain.controller);
      let service_text =
        if Sys.file_exists chain.service_file then
          Orest_web_tools.Files.read_file chain.service_file
        else ""
      in
      let service_names =
        List.map fst (let_bindings service_text) |> List.sort_uniq String.compare
      in
      List.iter
        (fun method_ ->
          if not (List.mem method_ service_names) then
            add
              (Printf.sprintf "%s: %s.%s is not defined in %s" chain.operation_id
                 chain.service_module method_ chain.service_file))
        chain.service_methods;
      List.iter
        (fun (port, method_) ->
          let port_file = port_file_of port in
          if not (Sys.file_exists port_file) then
            add
              (Printf.sprintf "%s: port %s has no %s" chain.operation_id port port_file)
          else if
            not (contains_word (Orest_web_tools.Files.read_file port_file) method_)
          then
            add
              (Printf.sprintf "%s: %s is not a field of %s" chain.operation_id method_
                 port);
          let adapters = adapters_of port in
          if List.length adapters <> 1 then
            add
              (Printf.sprintf "%s: port %s has %d infrastructure implementations"
                 chain.operation_id port (List.length adapters)))
        chain.port_methods;
      List.iter
        (fun query ->
          if not (List.mem_assoc query sql) then
            add
              (Printf.sprintf "%s: Queries.%s has no `-- name: %s` in db/queries/*.sql"
                 chain.operation_id query query))
        chain.queries)
    chains;
  (List.rev !problems, !infrastructure)

let print_chain chain =
  Printf.printf "%s  %s %s\n" chain.operation_id chain.meth chain.path;
  Printf.printf "  spec       %s:%d\n" chain.spec_file chain.spec_line;
  Printf.printf "  implement  %s:%d\n" chain.controller chain.controller_line;
  Printf.printf "  handler    %s (%s:%d)\n" chain.handler chain.controller
    chain.handler_line;
  Printf.printf "  calls      %s.%s\n" chain.service_module
    (match chain.service_methods with
    | [] -> "(none)"
    | methods -> String.concat ", " methods);
  Printf.printf "  service    %s\n" chain.service_file;
  Printf.printf "  ports      %s\n"
    (match chain.port_methods with
    | [] -> "(none)"
    | methods ->
        String.concat ", "
          (List.map (fun (port, method_) -> port ^ "." ^ method_) methods));
  Printf.printf "  adapters   %s\n"
    (match chain.adapters with
    | [] -> "(none)"
    | adapters -> String.concat ", " adapters);
  Printf.printf "  queries    %s\n"
    (match chain.queries with [] -> "(none)" | queries -> String.concat ", " queries);
  let files =
    sql_names ()
    |> List.filter (fun (name, _) -> List.mem name chain.queries)
    |> List.map snd |> List.sort_uniq String.compare
  in
  Printf.printf "  sql        %s\n"
    (match files with [] -> "(none)" | files -> String.concat ", " files)

(* The [trace] command of the application's tool: print one operation's chain, or
   verify the conventions with [--check]. *)
let run arguments =
  let check_mode = ref false in
  let options =
    [ ("--check", Arg.Set check_mode, "Verify the conventions and exit") ]
  in
  let operation_id = ref None in
  Orest_web_tools.Command.with_options
    ~anonymous:(fun argument -> operation_id := Some argument)
    "trace" options arguments
    (fun () ->
      let operations = operations () in
      let chains = List.filter_map chain_of operations in
      if !check_mode then (
        match check operations chains with
        | [], infrastructure ->
            Printf.printf "trace conventions hold (%d operations, %d infrastructure)\n"
              (List.length chains) infrastructure;
            0
        | problems, _ ->
            List.iter prerr_endline problems;
            Printf.eprintf "%d trace convention(s) violated\n" (List.length problems);
            1)
      else
        match !operation_id with
        | None ->
            List.iter (fun chain -> print_endline chain.operation_id) chains;
            prerr_endline "usage: trace <operation_id> | trace --check";
            2
        | Some operation_id -> (
            match
              List.find_opt
                (fun chain -> String.equal chain.operation_id operation_id)
                chains
            with
            | Some chain ->
                print_chain chain;
                0
            | None ->
                Printf.eprintf "unknown operation: %s\n" operation_id;
                2))

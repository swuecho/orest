(* Render the endpoint contract as a human-readable index.

   `make routes` prints this with a Source column so a reader can jump from the contract
   surface to the declaration that produced it. `--check FILE` verifies the committed,
   source-free copy that `make contract-check` enforces, so the index cannot drift from
   the endpoints the way a hand-written document would. The endpoints are built exactly
   as the OpenAPI export builds them, from the in-memory ports. *)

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

let method_name : Api_contract.http_method -> string = function
  | `GET -> "GET"
  | `POST -> "POST"
  | `PUT -> "PUT"
  | `PATCH -> "PATCH"
  | `DELETE -> "DELETE"

let method_rank : Api_contract.http_method -> int = function
  | `GET -> 0
  | `POST -> 1
  | `PUT -> 2
  | `PATCH -> 3
  | `DELETE -> 4

let location_name : Api_contract.parameter_location -> string = function
  | `Path -> "path"
  | `Query -> "query"
  | `Header -> "header"

let auth_name : Api_contract.security -> string = function
  | No_security -> "public"
  | Required_token scheme -> "required:" ^ scheme.Api_contract.scheme_name
  | Optional_token scheme -> "optional:" ^ scheme.Api_contract.scheme_name

let compare_operation (left : Api_contract.operation) (right : Api_contract.operation) =
  let by_path = String.compare left.path right.path in
  if by_path <> 0 then by_path
  else compare (method_rank left.meth) (method_rank right.meth)

let cells (operation : Api_contract.operation) =
  let parameters =
    operation.parameters
    |> List.map (fun (parameter : Api_contract.parameter) ->
        Printf.sprintf "%s:%s" parameter.name (location_name parameter.location))
    |> String.concat " "
  in
  let success =
    match operation.responses with
    | (response : Api_contract.response) :: _ -> response.status
    | [] -> ""
  in
  [
    method_name operation.meth;
    operation.path;
    operation.operation_id;
    auth_name operation.security;
    String.concat ", " operation.tags;
    parameters;
    (match operation.request_body with Some _ -> "yes" | None -> "");
    success;
  ]

(* A minimal substring search, so the index script does not depend on a regex library. *)
let find_substring haystack needle =
  let length = String.length haystack and width = String.length needle in
  let rec loop index =
    if index + width > length then None
    else if String.sub haystack index width = needle then Some index
    else loop (index + 1)
  in
  loop 0

let rec source_files directory =
  match Sys.readdir directory with
  | exception Sys_error _ -> []
  | entries ->
      Array.fold_left
        (fun files name ->
          if
            String.starts_with ~prefix:"_build" name
            || name = "node_modules" || name = ".git"
            || (String.length name > 0 && name.[0] = '.')
          then files
          else
            let path = Filename.concat directory name in
            if Sys.is_directory path then
              if Filename.basename path = "test" then files
              else source_files path @ files
            else if Filename.check_suffix name ".ml" then path :: files
            else files)
        [] entries

(* Map each operation id to the first declaration, as [file:line]. Operation ids are
   unique, so this is a reliable reverse index of the contract. *)
let index_operation_ids root =
  let table = Hashtbl.create 256 in
  let needle = "~operation_id:\"" in
  List.iter
    (fun file ->
      String.split_on_char '\n' (read_file file)
      |> List.iteri (fun index line ->
          match find_substring line needle with
          | None -> ()
          | Some at -> (
              let start = at + String.length needle in
              let rest = String.sub line start (String.length line - start) in
              match String.index_opt rest '"' with
              | None -> ()
              | Some stop ->
                  let operation_id = String.sub rest 0 stop in
                  if
                    String.length operation_id > 0
                    && not (Hashtbl.mem table operation_id)
                  then
                    Hashtbl.add table operation_id
                      (Printf.sprintf "%s:%d" file (index + 1)))))
    (source_files root);
  fun operation_id -> Option.value (Hashtbl.find_opt table operation_id) ~default:""

let render ~source ~source_of operations =
  let headers =
    [ "Method"; "Path"; "Operation"; "Auth"; "Tags"; "Parameters"; "Body"; "Success" ]
  in
  let headers = if source then headers @ [ "Source" ] else headers in
  let rows =
    List.map
      (fun operation ->
        cells operation @ if source then [ source_of operation.operation_id ] else [])
      operations
  in
  let widths =
    List.fold_left
      (fun widths row ->
        List.map2 (fun width cell -> max width (String.length cell)) widths row)
      (List.map String.length headers)
      rows
  in
  let line row =
    "| "
    ^ String.concat " | "
        (List.map2
           (fun width cell -> cell ^ String.make (width - String.length cell) ' ')
           widths row)
    ^ " |"
  in
  let separator =
    "| "
    ^ String.concat " | " (List.map (fun width -> String.make (max 3 width) '-') widths)
    ^ " |"
  in
  String.concat "\n"
    ([
       "# Endpoint index";
       "";
       "Generated by `make routes`; verified by `make contract-check`. Do not edit by";
       "hand. Each row is one operation the server derives its OpenAPI document from.";
       "";
       line headers;
       separator;
     ]
    @ List.map line rows)
  ^ "\n"

let () =
  let source = ref false in
  let output = ref None in
  let check = ref None in
  let update = ref None in
  let root = ref "lib" in
  let options =
    [
      ("--source", Arg.Set source, "Include a Source (file:line) column");
      ( "--output",
        Arg.String (fun path -> output := Some path),
        "Write the index to FILE" );
      ( "--check",
        Arg.String (fun path -> check := Some path),
        "Exit non-zero if FILE is not the current index" );
      ( "--update",
        Arg.String (fun path -> update := Some path),
        "Write the current index to FILE" );
      ( "--root",
        Arg.Set_string root,
        "Source root to scan for operation ids (default: lib)" );
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "route_index [--source] [--output FILE | --check FILE | --update FILE]";
  let config = Harness.config ~env:[ ("PUBLIC_API_URL", "http://localhost:8080") ] () in
  let operations =
    App.endpoints ~runtime:(Harness.runtime ~config ()) (Fake_ports.create ())
    |> Endpoint.contracts |> List.sort compare_operation
  in
  let source_of = index_operation_ids !root in
  match (!check, !update, !output) with
  | Some path, _, _ ->
      let expected = render ~source:false ~source_of operations in
      if Sys.file_exists path && read_file path = expected then
        Printf.printf "route index matches %s (%d operations)\n" path
          (List.length operations)
      else begin
        Printf.eprintf
          "route index %s is stale; run `make routes-baseline` to regenerate it\n" path;
        exit 1
      end
  | None, Some path, _ ->
      write_file path (render ~source:false ~source_of operations);
      Printf.printf "wrote %d operations to %s\n" (List.length operations) path
  | None, None, Some path ->
      write_file path (render ~source:!source ~source_of operations)
  | None, None, None -> print_string (render ~source:!source ~source_of operations)

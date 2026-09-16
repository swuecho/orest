(* Render the OpenAPI component schemas as a human-readable index.

   `routes.md` covers the endpoint surface; this covers the data surface, so a DTO field
   change is visible in a diff instead of only in the gitignored OpenAPI document. Like
   the route index, the committed copy is source-free (a line number would churn on an
   unrelated edit) and `--source` prints the declaration that produced each component. *)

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

let find_substring_from haystack needle from =
  let length = String.length haystack and width = String.length needle in
  let rec loop index =
    if index + width > length then None
    else if String.sub haystack index width = needle then Some index
    else loop (index + 1)
  in
  loop from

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

(* Map a component name to the first declaration that names it. The ppx attributes
   ([@openapi.component], [@openapi.brand]) and the runtime helpers
   ([Scalar_codec.brand ~component], [Wire.*], [Api_codec.Response.wrap ~component]) all
   quote the name, so one scan finds the DTO, domain record, or brand that produced it. *)
let index_components root =
  let table = Hashtbl.create 128 in
  let needles =
    [
      "openapi.component \"";
      "openapi.brand \"";
      "component:\"";
      "component = \"";
    ]
  in
  List.iter
    (fun file ->
      String.split_on_char '\n' (read_file file)
      |> List.iteri (fun index line ->
             List.iter
               (fun needle ->
                 match find_substring_from line needle 0 with
                 | None -> ()
                 | Some at ->
                     let start = at + String.length needle in
                     let rest =
                       String.sub line start (String.length line - start)
                     in
                     (match String.index_opt rest '"' with
                     | None -> ()
                     | Some stop ->
                         let name = String.sub rest 0 stop in
                         if
                           String.length name > 0
                           && not (Hashtbl.mem table name)
                         then
                           Hashtbl.add table name
                             (Printf.sprintf "%s:%d" file (index + 1))))
               needles))
    (source_files root);
  fun name -> Option.value (Hashtbl.find_opt table name) ~default:""

(* A JSON Schema rendered as one short type expression. The shapes the contract uses are
   a [$ref], an [anyOf] (option), an [enum], an [array], and a scalar. *)
let rec type_of_schema (schema : Yojson.Safe.t) : string =
  match schema with
  | `Assoc fields -> (
      match List.assoc_opt "$ref" fields with
      | Some (`String reference) -> (
          match List.rev (String.split_on_char '/' reference) with
          | name :: _ -> name
          | [] -> reference)
      | _ -> (
          match List.assoc_opt "anyOf" fields with
          | Some (`List variants) ->
              String.concat " or " (List.map type_of_schema variants)
          | _ -> (
              match List.assoc_opt "oneOf" fields with
              | Some (`List variants) ->
                  "one of " ^ String.concat ", " (List.map type_of_schema variants)
              | _ -> (
                  match List.assoc_opt "enum" fields with
                  | Some (`List values) ->
                      String.concat " or "
                        (List.map
                           (function
                             | `String value -> "\"" ^ value ^ "\""
                             | value -> Yojson.Safe.to_string value)
                           values)
                  | _ ->
                      let base =
                        match List.assoc_opt "type" fields with
                        | Some (`String value) -> value
                        | _ -> "json"
                      in
                      match List.assoc_opt "items" fields with
                      | Some items when String.equal base "array" ->
                          type_of_schema items ^ "[]"
                      | _ -> (
                          match List.assoc_opt "format" fields with
                          | Some (`String format) -> base ^ " (" ^ format ^ ")"
                          | _ -> base)))))
  | _ -> "json"

type row = {
  component : string;
  field : string;
  field_type : string;
  required : string;
}

let rows_of_component (name, schema) =
  let x_brand =
    match schema with
    | `Assoc fields -> List.mem_assoc "x-brand" fields
    | _ -> false
  in
  match schema with
  | `Assoc fields when List.mem_assoc "properties" fields ->
      let properties =
        match List.assoc_opt "properties" fields with
        | Some (`Assoc properties) -> properties
        | _ -> []
      in
      let required =
        match List.assoc_opt "required" fields with
        | Some (`List names) ->
            List.filter_map (function `String name -> Some name | _ -> None) names
        | _ -> []
      in
      List.map
        (fun (field, schema) ->
          {
            component = name;
            field;
            field_type = type_of_schema schema;
            required = if List.mem field required then "yes" else "";
          })
        properties
  | _ ->
      [
        {
          component = name;
          field = "—";
          field_type =
            (if x_brand then "id (" ^ type_of_schema schema ^ ")"
             else type_of_schema schema);
          required = "";
        };
      ]

let render ~source ~source_of components =
  let headers = [ "Component"; "Field"; "Type"; "Required" ] in
  let headers = if source then headers @ [ "Source" ] else headers in
  let line cells = "| " ^ String.concat " | " cells ^ " |" in
  let rows =
    List.concat_map rows_of_component components
    |> List.map (fun row ->
           [ row.component; row.field; row.field_type; row.required ]
           @ if source then [ source_of row.component ] else [])
  in
  let separator = List.map (fun _ -> "---") headers in
  String.concat "\n"
    ([ "# Schema index"; "";
       "Generated by `make schemas`; verified by `make contract-check`. Do not edit by";
       "hand. Each row is one field of one OpenAPI component, in declaration order, so a";
       "DTO change is visible here rather than only in the generated client. A component";
       "with no fields is a branded identifier scalar."; ""; line headers; line separator ]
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
      ("--output", Arg.String (fun path -> output := Some path), "Write the index to FILE");
      ( "--check",
        Arg.String (fun path -> check := Some path),
        "Exit non-zero if FILE is not the current index" );
      ( "--update",
        Arg.String (fun path -> update := Some path),
        "Write the current index to FILE" );
      ( "--root",
        Arg.Set_string root,
        "Source root to scan for component names (default: lib)" );
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "schema_index [--source] [--output FILE | --check FILE | --update FILE]";
  let config = Harness.config ~env:[ ("PUBLIC_API_URL", "http://localhost:8080") ] () in
  let document =
    App.endpoints ~runtime:(Harness.runtime ~config ()) (Fake_ports.create ())
    |> Endpoint.contracts
    |> Openapi_document.json ~title:App.api_title
         ~servers:[ Orest_config.Config.Public_url.to_string config.public_api_url ]
  in
  let components =
    match document with
    | `Assoc fields -> (
        match List.assoc_opt "components" fields with
        | Some (`Assoc components) -> (
            match List.assoc_opt "schemas" components with
            | Some (`Assoc schemas) ->
                List.sort (fun (left, _) (right, _) -> String.compare left right) schemas
            | _ -> [])
        | _ -> [])
    | _ -> []
  in
  let source_of = index_components !root in
  match (!check, !update, !output) with
  | Some path, _, _ ->
      let expected = render ~source:false ~source_of components in
      if Sys.file_exists path && read_file path = expected then
        Printf.printf "schema index matches %s (%d components)\n" path
          (List.length components)
      else begin
        Printf.eprintf
          "schema index %s is stale; run `make schemas-baseline` to regenerate it\n" path;
        exit 1
      end
  | None, Some path, _ ->
      write_file path (render ~source:false ~source_of components);
      Printf.printf "wrote %d components to %s\n" (List.length components) path
  | None, None, Some path ->
      write_file path (render ~source:!source ~source_of components)
  | None, None, None -> print_string (render ~source:!source ~source_of components)

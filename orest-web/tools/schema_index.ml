(* Render the OpenAPI component schemas as a human-readable index.

   `routes.md` covers the endpoint surface; this covers the data surface, so a DTO field
   change is visible in a diff instead of only in the gitignored OpenAPI document. Like
   the route index, the committed copy is source-free (a line number would churn on an
   unrelated edit) and `--source` prints the declaration that produced each component. *)

(* Map a component name to the first declaration that names it. The ppx attributes
   ([@openapi.component], [@openapi.brand]) and the runtime helpers
   ([Scalar_codec.brand ~component], [Wire.*], [Api_codec.Response.wrap ~component]) all
   quote the name, so one scan finds the DTO, domain record, or brand that produced it. *)
let index_components root =
  let table = Hashtbl.create 128 in
  let needles =
    [ "openapi.component \""; "openapi.brand \""; "component:\""; "component = \"" ]
  in
  List.iter
    (fun file ->
      String.split_on_char '\n' (Files.read_file file)
      |> List.iteri (fun index line ->
          List.iter
            (fun needle ->
              match Files.find_substring_from line needle 0 with
              | None -> ()
              | Some at -> (
                  let start = at + String.length needle in
                  let rest = String.sub line start (String.length line - start) in
                  match String.index_opt rest '"' with
                  | None -> ()
                  | Some stop ->
                      let name = String.sub rest 0 stop in
                      if String.length name > 0 && not (Hashtbl.mem table name) then
                        Hashtbl.add table name (Printf.sprintf "%s:%d" file (index + 1))
                  ))
            needles))
    (Files.source_files root);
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
                  | _ -> (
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
                          | _ -> base))))))
  | _ -> "json"

type row = {
  component : string;
  field : string;
  field_type : string;
  required : string;
}

let rows_of_component (name, schema) =
  let x_brand =
    match schema with `Assoc fields -> List.mem_assoc "x-brand" fields | _ -> false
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
            required = (if List.mem field required then "yes" else "");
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
    ([
       "# Schema index";
       "";
       "Generated by `make schemas`; verified by `make contract-check`. Do not edit by";
       "hand. Each row is one field of one OpenAPI component, in declaration order, so \
        a";
       "DTO change is visible here rather than only in the generated client. A \
        component";
       "with no fields is a branded identifier scalar.";
       "";
       line headers;
       line separator;
     ]
    @ List.map line rows)
  ^ "\n"

(* The component schemas of the OpenAPI document built from [operations], by name. *)
let components ~title operations =
  match Openapi_document.json ~title ~servers:[] operations with
  | `Assoc fields -> (
      match List.assoc_opt "components" fields with
      | Some (`Assoc components) -> (
          match List.assoc_opt "schemas" components with
          | Some (`Assoc schemas) ->
              List.sort (fun (left, _) (right, _) -> String.compare left right) schemas
          | _ -> [])
      | _ -> [])
  | _ -> []

(* The index of [components]. [root] is the source tree scanned for the declaration of
   each component. *)
let index ~source ~root components =
  render ~source ~source_of:(index_components root) components

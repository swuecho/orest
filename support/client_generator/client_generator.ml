(* Emit an OCaml client module from the contract. The generator reads only
   [Api_contract]; it depends on no application type, no codec, and no Dream handler.
   The runtime it targets is {!Api_client}, whose [call_decode]/[call_unit] interpret the
   response. Keeping the generated code thin means its correctness is mostly the
   runtime's correctness, which is unit-tested separately. *)

type param_type = PString | PInt | PBool | PList of param_type

let rec param_type_of_schema = function
  | `Assoc fields -> (
      match List.assoc_opt "type" fields with
      | Some (`String "integer") -> PInt
      | Some (`String "boolean") -> PBool
      | Some (`String "array") ->
          let items =
            Option.value (List.assoc_opt "items" fields) ~default:(`Assoc [])
          in
          PList (param_type_of_schema items)
      | _ -> PString)
  | _ -> PString

(* [X-Request-Id] -> [x_request_id], [getProjectRegistryEntry] ->
   [get_project_registry_entry]. Any run of non-alphanumerics becomes one underscore. *)
let snake_case name =
  let buffer = Buffer.create (String.length name + 8) in
  let underscore = ref false in
  String.iteri
    (fun index character ->
      match character with
      | 'A' .. 'Z' ->
          if index > 0 && (not !underscore) && Buffer.length buffer > 0 then
            Buffer.add_char buffer '_';
          Buffer.add_char buffer (Char.lowercase_ascii character);
          underscore := false
      | 'a' .. 'z' | '0' .. '9' ->
          Buffer.add_char buffer character;
          underscore := false
      | _ ->
          if Buffer.length buffer > 0 && not !underscore then Buffer.add_char buffer '_';
          underscore := true)
    name;
  let length = Buffer.length buffer in
  let rec first index =
    if index < length && Buffer.nth buffer index = '_' then first (index + 1) else index
  in
  let rec last index =
    if index > 0 && Buffer.nth buffer (index - 1) = '_' then last (index - 1) else index
  in
  let start = first 0 in
  let name = Buffer.sub buffer start (last length - start) in
  if String.equal name "" then "op"
  else if name.[0] >= '0' && name.[0] <= '9' then "op_" ^ name
  else name

let string_expr param_type variable =
  match param_type with
  | PString -> variable
  | PInt -> Printf.sprintf "string_of_int %s" variable
  | PBool -> Printf.sprintf "string_of_bool %s" variable
  | PList _ -> variable

(* A parameter becomes one function argument and one [("name", "value")] contribution. *)
type generated_argument = { argument : string; binding : string }

let binding ~wire_name ~label ~param_type ~required =
  let wire = Printf.sprintf "%S" wire_name in
  match param_type with
  | PList element when required ->
      Printf.sprintf "List.map (fun value -> (%s, %s)) %s" wire
        (string_expr element "value") label
  | PList element ->
      Printf.sprintf
        "(match %s with Some values -> List.map (fun value -> (%s, %s)) values | None \
         -> [])"
        label wire (string_expr element "value")
  | _ when required -> Printf.sprintf "[ (%s, %s) ]" wire (string_expr param_type label)
  | _ ->
      Printf.sprintf "(match %s with Some value -> [ (%s, %s) ] | None -> [])" label
        wire
        (string_expr param_type "value")

let generated_argument (parameter : Api_contract.parameter) =
  let label = snake_case parameter.name in
  let param_type = param_type_of_schema parameter.schema in
  (* The argument carries no type annotation: the binding built from it is passed to
     the runtime's [(string * string) list] and [Yojson.Safe.t] arguments, so OCaml
     infers [string], [int], [bool], or a list exactly as the schema says. Writing
     [~limit:int] would bind a variable named [int] instead, which is the common trap. *)
  let argument = if parameter.required then "~" ^ label else "?" ^ label in
  {
    argument;
    binding =
      binding ~wire_name:parameter.name ~label ~param_type ~required:parameter.required;
  }

let location_is location (parameter : Api_contract.parameter) =
  parameter.location = location

let expects_json (operation : Api_contract.operation) =
  List.exists
    (fun (response : Api_contract.response) ->
      match int_of_string_opt response.status with
      | Some status -> status >= 200 && status < 300 && Option.is_some response.schema
      | None -> false)
    operation.responses

let join_bindings bindings =
  String.concat " @ " (List.map (fun a -> a.binding) bindings)

let generate_operation ~runtime (operation : Api_contract.operation) =
  let select location =
    List.filter (location_is location) operation.parameters
    |> List.map generated_argument
  in
  let path = select `Path in
  let query = select `Query in
  let header = select `Header in
  let json = expects_json operation in
  let call = if json then runtime ^ ".call_decode" else runtime ^ ".call_unit" in
  (* A JSON operation takes its decoder, and an operation with a body takes its encoder,
     as labelled arguments, so read and written payloads use the application's own DTO
     types, inferred at the call site. *)
  let decode_argument = if json then [ "~decode" ] else [] in
  let body_arguments, encoded_body =
    match operation.request_body with
    | None -> ([], [])
    | Some body when body.required -> ([ "~encode"; "~body" ], [ "~body:(encode body)" ])
    | Some _ -> ([ "~encode"; "?body" ], [ "?body:(Option.map encode body)" ])
  in
  let arguments =
    List.map (fun argument -> argument.argument) (path @ query @ header)
    @ decode_argument @ [ "?(headers = [])" ] @ body_arguments
  in
  let call_arguments =
    [ Printf.sprintf "~operation_id:%S" operation.operation_id ]
    @ (if path = [] then [] else [ Printf.sprintf "~path:(%s)" (join_bindings path) ])
    @ (if query = [] then [] else [ Printf.sprintf "~query:(%s)" (join_bindings query) ])
    @ (if header = [] then [ "~headers" ]
       else [ Printf.sprintf "~headers:(headers @ %s)" (join_bindings header) ])
    @ decode_argument @ encoded_body
  in
  (* [~operation_id] stays on the function line; the remaining arguments are indented so
     a diff of two generated versions is readable. *)
  let first, rest =
    match call_arguments with
    | first :: rest -> (first, rest)
    | [] -> invalid_arg "client_generator: generated call has no arguments"
  in
  let call_lines =
    let prefix = "  " ^ call ^ " " in
    match rest with
    | [] -> [ prefix ^ first ^ " client" ]
    | _ ->
        ((prefix ^ first) :: List.map (fun argument -> "    " ^ argument) rest)
        @ [ "    client" ]
  in
  String.concat "\n"
    ([
       Printf.sprintf "let %s %s client ="
         (snake_case operation.operation_id)
         (String.concat " " arguments);
     ]
    @ call_lines)

let generate ?(runtime_module = "Api_client") operations =
  let names = Hashtbl.create (List.length operations) in
  List.iter
    (fun (operation : Api_contract.operation) ->
      let name = snake_case operation.operation_id in
      (match Hashtbl.find_opt names name with
      | Some other ->
          invalid_arg
            (Printf.sprintf
               "client_generator: operations %S and %S both generate the function %S"
               other operation.operation_id name)
      | None -> ());
      Hashtbl.add names name operation.operation_id)
    operations;
  let header =
    "(* Generated from the API contract by orest-web/client_generator. Do not edit. *)\n"
  in
  header
  ^ String.concat "\n\n"
      (List.map (generate_operation ~runtime:runtime_module) operations)
  ^ "\n"

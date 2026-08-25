open Ppxlib

let assoc fields = `Assoc fields
let attribute_name attribute = attribute.attr_name.txt

let string_attribute name attributes =
  let extract attribute =
    if String.equal (attribute_name attribute) name then
      match attribute.attr_payload with
      | PStr
          [
            {
              pstr_desc =
                Pstr_eval
                  ({ pexp_desc = Pexp_constant (Pconst_string (value, _, _)); _ }, _);
              _;
            };
          ] ->
          Some value
      | _ -> None
    else None
  in
  List.find_map extract attributes

let has_attribute names attributes =
  List.exists (fun attribute -> List.mem (attribute_name attribute) names) attributes

let expression_of_json ~loc json =
  let open Ast_builder.Default in
  pexp_apply ~loc
    (pexp_ident ~loc { txt = Longident.parse "Yojson.Safe.from_string"; loc })
    [ (Nolabel, estring ~loc (Yojson.Safe.to_string json)) ]

let generated_longident = function
  | Lident name -> Lident (name ^ "_openapi_schema")
  | Ldot (parent, name) -> Ldot (parent, name ^ "_openapi_schema")
  | Lapply _ -> invalid_arg "applied module paths are not supported"

let runtime_call ~loc name arguments =
  Ast_builder.Default.pexp_apply ~loc
    (Ast_builder.Default.pexp_ident ~loc
       { txt = Longident.parse ("Openapi_schema_runtime." ^ name); loc })
    (List.map (fun argument -> (Nolabel, argument)) arguments)

let rec schema_expression core_type =
  let loc = core_type.ptyp_loc in
  match core_type.ptyp_desc with
  | Ptyp_constr ({ txt = Lident ("string" | "bytes"); _ }, []) ->
      expression_of_json ~loc (assoc [ ("type", `String "string") ])
  | Ptyp_constr ({ txt = Lident ("int" | "int32" | "int64" | "nativeint"); _ }, []) ->
      expression_of_json ~loc (assoc [ ("type", `String "integer") ])
  | Ptyp_constr ({ txt = Lident "float"; _ }, []) ->
      expression_of_json ~loc (assoc [ ("type", `String "number") ])
  | Ptyp_constr ({ txt = Lident "bool"; _ }, []) ->
      expression_of_json ~loc (assoc [ ("type", `String "boolean") ])
  | Ptyp_constr ({ txt = Lident ("list" | "array"); _ }, [ item ]) ->
      runtime_call ~loc "array" [ schema_expression item ]
  | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) ->
      runtime_call ~loc "nullable" [ schema_expression item ]
  | Ptyp_constr ({ txt = Lapply _; _ }, []) ->
      Location.raise_errorf ~loc
        "openapi_schema: applied module types are not supported"
  | Ptyp_constr ({ txt = identifier; _ }, []) ->
      Ast_builder.Default.pexp_ident ~loc { txt = generated_longident identifier; loc }
  | Ptyp_constr (_, _ :: _) ->
      Location.raise_errorf ~loc
        "openapi_schema: parameterized named types are not supported"
  | _ -> Location.raise_errorf ~loc "openapi_schema: unsupported field type"

let schema_expression_of_record ~loc ~component fields =
  let open Ast_builder.Default in
  let property field =
    let name =
      Option.value ~default:field.pld_name.txt
        (string_attribute "key" field.pld_attributes)
    in
    let schema = schema_expression field.pld_type in
    let schema =
      match string_attribute "openapi.format" field.pld_attributes with
      | None -> schema
      | Some format -> runtime_call ~loc "with_format" [ estring ~loc format; schema ]
    in
    pexp_tuple ~loc [ estring ~loc name; schema ]
  in
  let required =
    fields
    |> List.filter (fun field ->
        let is_option =
          match field.pld_type.ptyp_desc with
          | Ptyp_constr ({ txt = Lident "option"; _ }, _) -> true
          | _ -> false
        in
        ((not is_option) || has_attribute [ "openapi.required" ] field.pld_attributes)
        && not (has_attribute [ "default"; "jsonschema.default" ] field.pld_attributes))
    |> List.map (fun field ->
        Option.value ~default:field.pld_name.txt
          (string_attribute "key" field.pld_attributes))
  in
  pexp_apply ~loc
    (pexp_ident ~loc { txt = Longident.parse "Openapi_schema_runtime.record"; loc })
    ((match component with
       | None -> []
       | Some name -> [ (Labelled "component", estring ~loc name) ])
    @ [
        (Labelled "required", elist ~loc (List.map (estring ~loc) required));
        (Nolabel, elist ~loc (List.map property fields));
      ])

let generated_name type_name = type_name ^ "_openapi_schema"

let structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  List.map
    (fun declaration ->
      let expression =
        match declaration.ptype_kind with
        | Ptype_record fields ->
            schema_expression_of_record ~loc
              ~component:
                (string_attribute "openapi.component" declaration.ptype_attributes)
              fields
        | _ ->
            Location.raise_errorf ~loc:declaration.ptype_loc
              "openapi_schema currently supports record types"
      in
      Ast_builder.Default.pstr_value ~loc Nonrecursive
        [
          Ast_builder.Default.value_binding ~loc
            ~pat:
              (Ast_builder.Default.pvar ~loc
                 (generated_name declaration.ptype_name.txt))
            ~expr:expression;
        ])
    declarations

let () =
  Deriving.add "openapi_schema"
    ~str_type_decl:(Deriving.Generator.V2.make_noarg structure)
  |> Deriving.ignore

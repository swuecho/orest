open Ppxlib

let assoc fields = `Assoc fields

let rec schema_of_type core_type =
  let schema =
    match core_type.ptyp_desc with
    | Ptyp_constr ({ txt = Lident ("string" | "bytes"); _ }, []) ->
        assoc [ ("type", `String "string") ]
    | Ptyp_constr ({ txt = Lident ("int" | "int32" | "int64" | "nativeint"); _ }, []) ->
        assoc [ ("type", `String "integer") ]
    | Ptyp_constr ({ txt = Lident "float"; _ }, []) ->
        assoc [ ("type", `String "number") ]
    | Ptyp_constr ({ txt = Lident "bool"; _ }, []) ->
        assoc [ ("type", `String "boolean") ]
    | Ptyp_constr ({ txt = Lident ("list" | "array"); _ }, [ item ]) ->
        assoc [ ("type", `String "array"); ("items", schema_of_type item) ]
    | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) ->
        assoc [ ("anyOf", `List [ schema_of_type item; assoc [ ("type", `String "null") ] ]) ]
    | _ ->
        Location.raise_errorf ~loc:core_type.ptyp_loc
          "openapi_schema: unsupported field type"
  in
  schema

let attribute_name attribute = attribute.attr_name.txt

let string_attribute name attributes =
  let extract attribute =
    if String.equal (attribute_name attribute) name then
      match attribute.attr_payload with
      | PStr [ { pstr_desc = Pstr_eval ({ pexp_desc = Pexp_constant (Pconst_string (value, _, _)); _ }, _); _ } ] ->
          Some value
      | _ -> None
    else None
  in
  List.find_map extract attributes

let has_attribute names attributes =
  List.exists
    (fun attribute -> List.mem (attribute_name attribute) names)
    attributes

let schema_of_record fields =
  let property field =
    let name =
      Option.value ~default:field.pld_name.txt
        (string_attribute "key" field.pld_attributes)
    in
    (name, schema_of_type field.pld_type)
  in
  let required =
    fields
    |> List.filter (fun field ->
           let is_option =
             match field.pld_type.ptyp_desc with
             | Ptyp_constr ({ txt = Lident "option"; _ }, _) -> true
             | _ -> false
           in
           not is_option
           && not (has_attribute [ "default"; "jsonschema.default" ] field.pld_attributes))
    |> List.map (fun field ->
           `String
             (Option.value ~default:field.pld_name.txt
                (string_attribute "key" field.pld_attributes)))
  in
  assoc
    [ ("type", `String "object");
      ("properties", assoc (List.map property fields));
      ("required", `List required);
      ("additionalProperties", `Bool false) ]

let generated_name type_name = type_name ^ "_openapi_schema"

let expression_of_json ~loc json =
  let open Ast_builder.Default in
  pexp_apply ~loc
    (pexp_ident ~loc
       { txt = Longident.parse "Yojson.Safe.from_string"; loc })
    [ (Nolabel, estring ~loc (Yojson.Safe.to_string json)) ]

let structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  List.map
    (fun declaration ->
      let schema =
        match declaration.ptype_kind with
        | Ptype_record fields -> schema_of_record fields
        | _ ->
            Location.raise_errorf ~loc:declaration.ptype_loc
              "openapi_schema currently supports record types"
      in
      Ast_builder.Default.pstr_value ~loc Nonrecursive
        [ Ast_builder.Default.value_binding ~loc
            ~pat:(Ast_builder.Default.pvar ~loc (generated_name declaration.ptype_name.txt))
            ~expr:(expression_of_json ~loc schema) ])
    declarations

let () =
  Deriving.add "openapi_schema"
    ~str_type_decl:(Deriving.Generator.V2.make_noarg structure)
  |> Deriving.ignore

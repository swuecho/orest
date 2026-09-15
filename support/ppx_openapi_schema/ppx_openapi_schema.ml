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

let json_of_integer value =
  match int_of_string_opt value with Some value -> `Int value | None -> `String value

let json_of_number value =
  match int_of_string_opt value with
  | Some value -> `Int value
  | None -> (
      match float_of_string_opt value with
      | Some value -> `Float value
      | None -> `String value)

let generated_longident = function
  | Lident name -> Lident (name ^ "_openapi_schema")
  | Ldot (parent, name) -> Ldot (parent, name ^ "_openapi_schema")
  | Lapply _ -> invalid_arg "applied module paths are not supported"

let runtime_apply ~loc name arguments =
  Ast_builder.Default.pexp_apply ~loc
    (Ast_builder.Default.pexp_ident ~loc
       { txt = Longident.parse ("Openapi_schema_runtime." ^ name); loc })
    arguments

let runtime_call ~loc name arguments =
  runtime_apply ~loc name (List.map (fun argument -> (Nolabel, argument)) arguments)

let constraints_expression ~loc constraints =
  let open Ast_builder.Default in
  elist ~loc
    (List.map
       (fun (name, json) ->
         pexp_tuple ~loc [ estring ~loc name; expression_of_json ~loc json ])
       constraints)

(* [@openapi.*] field attributes become JSON Schema constraint keywords. They are
   applied through [Openapi_schema_runtime.constrain], so a constraint on an [option]
   field lands on the concrete branch of its [anyOf]. *)
let field_constraints field =
  let attributes = field.pld_attributes in
  let constraint_of attribute keyword to_json =
    Option.map
      (fun value -> (keyword, to_json value))
      (string_attribute attribute attributes)
  in
  List.filter_map Fun.id
    [
      constraint_of "openapi.format" "format" (fun value -> `String value);
      constraint_of "openapi.description" "description" (fun value -> `String value);
      constraint_of "openapi.pattern" "pattern" (fun value -> `String value);
      constraint_of "openapi.min" "minimum" json_of_number;
      constraint_of "openapi.max" "maximum" json_of_number;
      constraint_of "openapi.minLength" "minLength" json_of_integer;
      constraint_of "openapi.maxLength" "maxLength" json_of_integer;
      constraint_of "openapi.minItems" "minItems" json_of_integer;
      constraint_of "openapi.maxItems" "maxItems" json_of_integer;
      (match string_attribute "openapi.enum" attributes with
      | None -> None
      | Some value ->
          Some
            ( "enum",
              `List
                (value |> String.split_on_char ','
                |> List.map (fun item -> `String (String.trim item))) ));
    ]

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

let record_schema_expression ~loc ?component fields =
  let open Ast_builder.Default in
  let property field =
    let name =
      Option.value ~default:field.pld_name.txt
        (string_attribute "key" field.pld_attributes)
    in
    let schema = schema_expression field.pld_type in
    let schema =
      match field_constraints field with
      | [] -> schema
      | constraints ->
          runtime_call ~loc "constrain"
            [ constraints_expression ~loc constraints; schema ]
    in
    (* [@openapi.brand "ProjectId"] names the field's scalar as a component and marks it
       as a brand, so a generated client uses a nominal type for it. *)
    let schema =
      match string_attribute "openapi.brand" field.pld_attributes with
      | None -> schema
      | Some name -> runtime_call ~loc "brand" [ estring ~loc name; schema ]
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
  runtime_apply ~loc "record"
    ((match component with
       | None -> []
       | Some name -> [ (Labelled "component", estring ~loc name) ])
    @ [
        (Labelled "required", elist ~loc (List.map (estring ~loc) required));
        (Nolabel, elist ~loc (List.map property fields));
      ])

let schema_expression_of_record ~loc ~component fields =
  record_schema_expression ~loc ?component fields

let generated_name type_name = type_name ^ "_openapi_schema"

(* [ppx_deriving_yojson] encodes a constructor with arguments as
   [["Name", arg, ...]], so a payload variant becomes a [oneOf] of such tagged arrays.
   A variant whose constructors are all nullary keeps the compact string [enum] form
   used by hand-written string codecs. *)
let schema_expression_of_variant ~loc ~component constructors =
  let constructor_name constructor =
    Option.value ~default:constructor.pcd_name.txt
      (string_attribute "openapi.name" constructor.pcd_attributes)
  in
  let all_nullary =
    List.for_all
      (fun constructor ->
        match constructor.pcd_args with Pcstr_tuple [] -> true | _ -> false)
      constructors
  in
  if all_nullary then
    expression_of_json ~loc
      (assoc
         ([
            ("type", `String "string");
            ( "enum",
              `List
                (List.map
                   (fun constructor -> `String (constructor_name constructor))
                   constructors) );
          ]
         @
         match component with
         | None -> []
         | Some name -> [ ("x-component-name", `String name) ]))
  else
    let branch constructor =
      let name = constructor_name constructor in
      let arguments =
        match constructor.pcd_args with
        | Pcstr_tuple [] -> []
        | Pcstr_tuple types -> List.map schema_expression types
        | Pcstr_record labels -> [ record_schema_expression ~loc labels ]
      in
      runtime_call ~loc "tagged"
        [
          Ast_builder.Default.estring ~loc name;
          Ast_builder.Default.elist ~loc arguments;
        ]
    in
    runtime_apply ~loc "one_of"
      ((match component with
         | None -> []
         | Some name ->
             [ (Labelled "component", Ast_builder.Default.estring ~loc name) ])
      @ [ (Nolabel, Ast_builder.Default.elist ~loc (List.map branch constructors)) ])

let structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  List.map
    (fun declaration ->
      let component =
        string_attribute "openapi.component" declaration.ptype_attributes
      in
      let expression =
        match declaration.ptype_kind with
        | Ptype_record fields -> schema_expression_of_record ~loc ~component fields
        | Ptype_variant constructors ->
            schema_expression_of_variant ~loc ~component constructors
        | _ ->
            Location.raise_errorf ~loc:declaration.ptype_loc
              "openapi_schema currently supports record and variant types"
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

(* [response_codec] and [request_codec] emit the framework adapters for a DTO that has
   already derived [to_yojson]/[of_yojson] and [openapi_schema]. Deriving the codec
   from the same type declaration means the encoder/decoder and the schema cannot
   drift apart. *)

let module_expression ~loc ~type_name bindings =
  let open Ast_builder.Default in
  let declaration =
    pstr_type ~loc Recursive
      [
        type_declaration ~loc ~name:{ txt = "t"; loc } ~params:[] ~cstrs:[]
          ~kind:Ptype_abstract ~private_:Public
          ~manifest:
            (Some (ptyp_constr ~loc { txt = Longident.Lident type_name; loc } []));
      ]
  in
  let binding (name, source) =
    pstr_value ~loc Nonrecursive
      [
        value_binding ~loc ~pat:(pvar ~loc name)
          ~expr:(pexp_ident ~loc { txt = Longident.Lident source; loc });
      ]
  in
  pmod_structure ~loc (declaration :: List.map binding bindings)

let response_codec_structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  let open Ast_builder.Default in
  List.map
    (fun declaration ->
      let name = declaration.ptype_name.txt in
      let module_ =
        module_expression ~loc ~type_name:name
          [
            ("to_yojson", name ^ "_to_yojson");
            ("openapi_schema", name ^ "_openapi_schema");
          ]
      in
      let expr =
        pexp_apply ~loc
          (pexp_ident ~loc
             { txt = Longident.parse "Api_codec.Response.of_module"; loc })
          [ (Nolabel, pexp_pack ~loc module_) ]
      in
      pstr_value ~loc Nonrecursive
        [ value_binding ~loc ~pat:(pvar ~loc (name ^ "_response")) ~expr ])
    declarations

let request_codec_structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  let open Ast_builder.Default in
  List.map
    (fun declaration ->
      let name = declaration.ptype_name.txt in
      let module_ =
        module_expression ~loc ~type_name:name
          [
            ("of_yojson", name ^ "_of_yojson");
            ("openapi_schema", name ^ "_openapi_schema");
          ]
      in
      let body =
        pexp_apply ~loc
          (pexp_ident ~loc { txt = Longident.parse "Api_codec.Request.of_module"; loc })
          [
            (Nolabel, pexp_pack ~loc module_);
            ( Labelled "validate",
              pexp_ident ~loc { txt = Longident.Lident "validate"; loc } );
          ]
      in
      let expr = pexp_fun ~loc (Labelled "validate") None (pvar ~loc "validate") body in
      pstr_value ~loc Nonrecursive
        [ value_binding ~loc ~pat:(pvar ~loc (name ^ "_codec")) ~expr ])
    declarations

let () =
  Deriving.add "response_codec"
    ~str_type_decl:(Deriving.Generator.V2.make_noarg response_codec_structure)
  |> Deriving.ignore;
  Deriving.add "request_codec"
    ~str_type_decl:(Deriving.Generator.V2.make_noarg request_codec_structure)
  |> Deriving.ignore

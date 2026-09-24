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
  | Ptyp_constr ({ txt = Ldot (Lident "Json_field", "t"); _ }, [ item ]) ->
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
    let schema =
      match field.pld_type.ptyp_desc with
      | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ])
        when has_attribute [ "patch.non_null" ] field.pld_attributes ->
          schema_expression item
      | _ -> schema_expression field.pld_type
    in
    let schema =
      match field_constraints field with
      | [] -> schema
      | constraints ->
          runtime_call ~loc "constrain"
            [ constraints_expression ~loc constraints; schema ]
    in
    (* [@openapi.brand "ProjectId"] names the field's scalar as a component and flags it
       as an identifier kind. *)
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

(* Request constraints reuse the schema attributes; no second validation vocabulary.
   Domain conversion remains the explicit [~validate] callback. *)
let rec constraint_json ~loc typ value =
  let open Ast_builder.Default in
  let call name args =
    pexp_apply ~loc
      (pexp_ident ~loc { txt = Longident.parse name; loc })
      (List.map (fun arg -> (Nolabel, arg)) args)
  in
  let variant name value = pexp_variant ~loc name (Some value) in
  match typ.ptyp_desc with
  | Ptyp_constr ({ txt = Lident "string"; _ }, []) -> variant "String" value
  | Ptyp_constr ({ txt = Lident "int"; _ }, []) -> variant "Int" value
  | Ptyp_constr ({ txt = Lident "float"; _ }, []) -> variant "Float" value
  | Ptyp_constr ({ txt = Lident "int32"; _ }, []) ->
      variant "Intlit" (call "Int32.to_string" [ value ])
  | Ptyp_constr ({ txt = Lident "int64"; _ }, []) ->
      variant "Intlit" (call "Int64.to_string" [ value ])
  | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) ->
      pexp_match ~loc value
        [
          case
            ~lhs:(ppat_construct ~loc { txt = Lident "None"; loc } None)
            ~guard:None
            ~rhs:(pexp_variant ~loc "Null" None);
          case
            ~lhs:
              (ppat_construct ~loc { txt = Lident "Some"; loc }
                 (Some (pvar ~loc "item")))
            ~guard:None
            ~rhs:(constraint_json ~loc item (evar ~loc "item"));
        ]
  | Ptyp_constr ({ txt = Lident ("list" | "array") as container; _ }, [ _ ]) ->
      let values =
        if container = Lident "array" then call "Array.to_list" [ value ] else value
      in
      variant "List"
        (call "List.map"
           [
             pexp_fun ~loc Nolabel None (ppat_any ~loc) (pexp_variant ~loc "Null" None);
             values;
           ])
  | Ptyp_constr ({ txt = Ldot (Lident "Json_field", "t"); _ }, [ item ]) ->
      pexp_match ~loc value
        [
          case
            ~lhs:
              (ppat_construct ~loc
                 { txt = Longident.parse "Json_field.Value"; loc }
                 (Some (pvar ~loc "item")))
            ~guard:None
            ~rhs:(constraint_json ~loc item (evar ~loc "item"));
          case ~lhs:(ppat_any ~loc) ~guard:None ~rhs:(pexp_variant ~loc "Null" None);
        ]
  | _ ->
      Location.raise_errorf ~loc:typ.ptyp_loc
        "request_codec: constraints require a string, number, option, list, or array \
         field"

let validate_constraints field constraints =
  let rec concrete typ =
    match typ.ptyp_desc with
    | Ptyp_constr
        ({ txt = Lident "option" | Ldot (Lident "Json_field", "t"); _ }, [ item ]) ->
        concrete item
    | Ptyp_constr ({ txt = Lident name; _ }, _) -> name
    | _ -> "custom"
  in
  let kind = concrete field.pld_type in
  List.iter
    (fun (key, value) ->
      let allowed =
        match key with
        | "minLength" | "maxLength" | "enum" -> kind = "string"
        | "minimum" | "maximum" -> List.mem kind [ "int"; "int32"; "int64"; "float" ]
        | "minItems" | "maxItems" -> List.mem kind [ "list"; "array" ]
        | _ -> false
      in
      if not allowed then
        Location.raise_errorf ~loc:field.pld_loc
          "request_codec: %s is not a supported constraint on %s" key kind;
      match (key, value) with
      | ("minLength" | "maxLength" | "minItems" | "maxItems"), `Int n when n >= 0 -> ()
      | ("minimum" | "maximum"), `Int _ -> ()
      | ("minimum" | "maximum"), `Float n when Float.is_finite n -> ()
      | "enum", `List (_ :: _) -> ()
      | _ ->
          Location.raise_errorf ~loc:field.pld_loc
            "request_codec: invalid %s constraint" key)
    constraints;
  List.iter
    (fun (lower, upper) ->
      let number = function
        | `Int n -> Some (float_of_int n)
        | `Float n -> Some n
        | _ -> None
      in
      match (List.assoc_opt lower constraints, List.assoc_opt upper constraints) with
      | Some low, Some high -> (
          match (number low, number high) with
          | Some low, Some high when low > high ->
              Location.raise_errorf ~loc:field.pld_loc "request_codec: %s exceeds %s"
                lower upper
          | _ -> ())
      | _ -> ())
    [ ("minimum", "maximum"); ("minLength", "maxLength"); ("minItems", "maxItems") ]

let checked_validator ~loc ~type_name fields =
  let open Ast_builder.Default in
  let checks =
    List.filter_map
      (fun field ->
        let constraints =
          field_constraints field
          |> List.filter (fun (key, _) ->
              not (List.mem key [ "format"; "description" ]))
        in
        if List.mem_assoc "pattern" constraints then
          Location.raise_errorf ~loc:field.pld_loc
            "request_codec: pattern validation is not supported; use an explicit \
             domain parser";
        validate_constraints field constraints;
        match constraints with
        | [] -> None
        | _ ->
            let name =
              Option.value ~default:field.pld_name.txt
                (string_attribute "key" field.pld_attributes)
            in
            let value =
              pexp_field ~loc (evar ~loc "value")
                { txt = Lident field.pld_name.txt; loc }
            in
            let schema = expression_of_json ~loc (`Assoc constraints) in
            let schema =
              match field.pld_type.ptyp_desc with
              | Ptyp_constr
                  ({ txt = Lident "option" | Ldot (Lident "Json_field", "t"); _ }, _) ->
                  runtime_call ~loc "nullable" [ schema ]
              | _ -> schema
            in
            Some
              (pexp_tuple ~loc
                 [
                   estring ~loc name; schema; constraint_json ~loc field.pld_type value;
                 ]))
      fields
  in
  match checks with
  | [] -> evar ~loc "validate"
  | _ ->
      let check =
        pexp_apply ~loc
          (pexp_ident ~loc
             { txt = Longident.parse "Api_codec.Request.check_fields"; loc })
          [ (Nolabel, elist ~loc checks) ]
      in
      let body =
        pexp_apply ~loc
          (pexp_ident ~loc { txt = Longident.parse "Result.bind"; loc })
          [
            (Nolabel, check);
            ( Nolabel,
              pexp_fun ~loc Nolabel None
                (ppat_construct ~loc { txt = Lident "()"; loc } None)
                (pexp_apply ~loc (evar ~loc "validate")
                   [ (Nolabel, evar ~loc "value") ]) );
          ]
      in
      pexp_fun ~loc Nolabel None
        (ppat_constraint ~loc (pvar ~loc "value")
           (ptyp_constr ~loc { txt = Lident type_name; loc } []))
        body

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
              checked_validator ~loc ~type_name:name
                (match declaration.ptype_kind with
                | Ptype_record fields -> fields
                | _ -> []) );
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

(* Derive a partial request from an explicit editable-field record. A nullable
   source field gets three states; a non-nullable one rejects explicit null. *)
let decoder_expression typ =
  Ast_builder.Default.pexp_extension ~loc:typ.ptyp_loc
    ({ txt = "ppx_deriving_yojson.derive.of_yojson"; loc = typ.ptyp_loc }, PTyp typ)

let patch_structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  let open Ast_builder.Default in
  let attribute name expression =
    {
      attr_name = { txt = name; loc };
      attr_payload = PStr [ pstr_eval ~loc expression [] ];
      attr_loc = loc;
    }
  in
  List.concat_map
    (fun declaration ->
      if declaration.ptype_params <> [] then
        Location.raise_errorf ~loc "patch: type parameters are not supported";
      let fields =
        match declaration.ptype_kind with
        | Ptype_record fields -> fields
        | _ -> Location.raise_errorf ~loc "patch: expected an editable-field record"
      in
      let fields =
        List.map
          (fun field ->
            let nullable, item =
              match field.pld_type.ptyp_desc with
              | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) -> (true, item)
              | _ -> (false, field.pld_type)
            in
            let typ =
              ptyp_constr ~loc
                {
                  txt = Longident.parse (if nullable then "Json_field.t" else "option");
                  loc;
                }
                [ item ]
            in
            let decoder =
              pexp_apply ~loc
                (pexp_ident ~loc
                   {
                     txt =
                       Longident.parse
                         (if nullable then "Json_field.of_yojson"
                          else "Json_field.present_of_yojson");
                     loc;
                   })
                [ (Nolabel, decoder_expression item) ]
            in
            let default =
              pexp_construct ~loc
                {
                  txt =
                    Longident.parse (if nullable then "Json_field.Absent" else "None");
                  loc;
                }
                None
            in
            let attrs =
              List.filter
                (fun a ->
                  not
                    (List.mem (attribute_name a)
                       [ "default"; "openapi.required"; "of_yojson" ]))
                field.pld_attributes
            in
            {
              field with
              pld_type = typ;
              pld_attributes =
                (attrs
                @ [ attribute "default" default; attribute "of_yojson" decoder ]
                @ if nullable then [] else [ attribute "patch.non_null" (eunit ~loc) ]);
            })
          fields
      in
      let deriving =
        match
          Parse.implementation
            (Lexing.from_string
               "type t = { x : int } [@@deriving of_yojson { strict = true }, \
                openapi_schema, request_codec]")
        with
        | [ { pstr_desc = Pstr_type (_, [ d ]); _ } ] -> d.ptype_attributes
        | _ -> Location.raise_errorf ~loc "patch: invalid internal deriving declaration"
      in
      let component =
        let name =
          match string_attribute "patch.component" declaration.ptype_attributes with
          | Some name -> Some name
          | None ->
              Option.map
                (fun name -> name ^ "Patch")
                (string_attribute "openapi.component" declaration.ptype_attributes)
        in
        match name with
        | None -> []
        | Some name -> [ attribute "openapi.component" (estring ~loc name) ]
      in
      let name = declaration.ptype_name.txt in
      let patch_type = name ^ "_patch" in
      let typed name type_name =
        ppat_constraint ~loc (pvar ~loc name)
          (ptyp_constr ~loc { txt = Lident type_name; loc } [])
      in
      let values =
        List.map
          (fun field ->
            let label = { txt = Lident field.pld_name.txt; loc } in
            let original = pexp_field ~loc (evar ~loc "current") label in
            let change = pexp_field ~loc (evar ~loc "patch") label in
            let nullable =
              match field.pld_type.ptyp_desc with
              | Ptyp_constr ({ txt = Ldot (Lident "Json_field", "t"); _ }, _) -> true
              | _ -> false
            in
            let changed =
              if nullable then
                pexp_apply ~loc
                  (pexp_ident ~loc
                     { txt = Longident.parse "Json_field.to_option"; loc })
                  [ (Nolabel, change) ]
              else change
            in
            ( label,
              pexp_apply ~loc
                (pexp_ident ~loc { txt = Longident.parse "Option.value"; loc })
                [ (Labelled "default", original); (Nolabel, changed) ] ))
          fields
      in
      let apply =
        pexp_fun ~loc Nolabel None (typed "current" name)
          (pexp_fun ~loc Nolabel None (typed "patch" patch_type)
             (pexp_constraint ~loc
                (pexp_record ~loc values None)
                (ptyp_constr ~loc { txt = Lident name; loc } [])))
      in
      [
        pstr_type ~loc Recursive
          [
            {
              declaration with
              ptype_name = { txt = patch_type; loc };
              ptype_kind = Ptype_record fields;
              ptype_manifest = None;
              ptype_attributes = deriving @ component;
            };
          ];
        pstr_value ~loc Nonrecursive
          [ value_binding ~loc ~pat:(pvar ~loc (name ^ "_apply_patch")) ~expr:apply ];
      ])
    declarations

let () =
  Deriving.add "patch" ~str_type_decl:(Deriving.Generator.V2.make_noarg patch_structure)
  |> Deriving.ignore

(* A row mapping is an ordinary record expression with explicit parsers on fields.
   Expand to fail-fast binds; never guess domain meaning from a column name. *)
let stored_row_expression ~loc operation fields =
  let open Ast_builder.Default in
  let parser attributes =
    let found =
      List.filter
        (fun a ->
          List.mem (attribute_name a)
            [ "stored.parse"; "stored.optional"; "stored.list" ])
        attributes
    in
    match found with
    | [] -> None
    | [ attribute ] -> (
        match attribute.attr_payload with
        | PStr [ { pstr_desc = Pstr_eval (expression, _); _ } ] ->
            Some (attribute_name attribute, expression)
        | _ ->
            Location.raise_errorf ~loc:attribute.attr_loc
              "stored_row: expected a parser expression")
    | _ -> Location.raise_errorf ~loc "stored_row: choose one parser per field"
  in
  let bindings =
    List.mapi
      (fun index (label, source) ->
        let binding = "__stored_field_" ^ string_of_int index in
        let expression =
          match parser source.pexp_attributes with
          | None -> pexp_construct ~loc { txt = Lident "Ok"; loc } (Some source)
          | Some (kind, parse) ->
              let field =
                match label.txt with
                | Lident field | Ldot (_, field) -> field
                | _ -> Location.raise_errorf ~loc "stored_row: invalid record label"
              in
              let fn =
                match kind with
                | "stored.optional" -> "parse_option"
                | "stored.list" -> "parse_list"
                | _ -> "parse"
              in
              pexp_apply ~loc
                (pexp_ident ~loc { txt = Longident.parse ("Stored_value." ^ fn); loc })
                [
                  (Labelled "operation", operation);
                  (Labelled "field", estring ~loc field);
                  (Nolabel, parse);
                  ( Nolabel,
                    {
                      source with
                      pexp_attributes =
                        List.filter
                          (fun a ->
                            not
                              (List.mem (attribute_name a)
                                 [ "stored.parse"; "stored.optional"; "stored.list" ]))
                          source.pexp_attributes;
                    } );
                ]
        in
        (label, binding, expression))
      fields
  in
  let result =
    pexp_construct ~loc { txt = Lident "Ok"; loc }
      (Some
         (pexp_record ~loc
            (List.map (fun (label, name, _) -> (label, evar ~loc name)) bindings)
            None))
  in
  List.fold_right
    (fun (_, name, expression) body ->
      pexp_apply ~loc
        (pexp_ident ~loc { txt = Longident.parse "Result.bind"; loc })
        [
          (Nolabel, expression);
          (Nolabel, pexp_fun ~loc Nolabel None (pvar ~loc name) body);
        ])
    bindings result

let () =
  let extension =
    Extension.V3.declare "stored_row" Extension.Context.expression
      Ast_pattern.(single_expr_payload __)
      (fun ~ctxt expression ->
        let loc = Expansion_context.Extension.extension_point_loc ctxt in
        match expression.pexp_desc with
        | Pexp_apply
            (operation, [ (Nolabel, { pexp_desc = Pexp_record (fields, None); _ }) ]) ->
            stored_row_expression ~loc operation fields
        | _ ->
            Location.raise_errorf ~loc
              "stored_row: expected operation { field = source [@stored.parse parser]; \
               ... }")
  in
  Driver.register_transformation "stored_row"
    ~rules:[ Context_free.Rule.extension extension ]

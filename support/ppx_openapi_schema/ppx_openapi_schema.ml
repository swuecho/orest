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

let expression_attribute name attributes =
  List.find_map
    (fun attribute ->
      if String.equal (attribute_name attribute) name then
        match attribute.attr_payload with
        | PStr [ { pstr_desc = Pstr_eval (expression, _); _ } ] -> Some expression
        | _ ->
            Location.raise_errorf ~loc:attribute.attr_loc "[@%s] takes an expression"
              name
      else None)
    attributes

let has_attribute names attributes =
  List.exists (fun attribute -> List.mem (attribute_name attribute) names) attributes

let is_json_field_type = function
  | {
      ptyp_desc =
        Ptyp_constr
          ( {
              txt =
                ( Ldot (Lident "Json_field", "t")
                | Ldot (Ldot (Lident ("Orest_web" | "Dto_support"), "Json_field"), "t")
                  );
              _;
            },
            [ item ] );
      _;
    } ->
      Some item
  | _ -> None

let snake_to_camel name =
  let len = String.length name in
  let buf = Buffer.create len in
  let upper = ref false in
  for i = 0 to len - 1 do
    match name.[i] with
    | '_' when Buffer.length buf > 0 -> upper := true
    | '_' -> Buffer.add_char buf '_'
    | c ->
        Buffer.add_char buf (if !upper then Char.uppercase_ascii c else c);
        upper := false
  done;
  Buffer.contents buf

let rename_all_strategy attributes =
  List.find_map
    (fun attribute ->
      if String.equal (attribute_name attribute) "openapi.rename_all" then
        match attribute.attr_payload with
        | PStr
            [
              {
                pstr_desc =
                  Pstr_eval
                    ( {
                        pexp_desc = Pexp_constant (Pconst_string ("camelCase", _, _));
                        _;
                      },
                      _ );
                _;
              };
            ] ->
            Some (attribute.attr_loc, snake_to_camel)
        | _ ->
            Location.raise_errorf ~loc:attribute.attr_loc
              "openapi.rename_all: expected \"camelCase\""
      else None)
    attributes

(* [@@openapi.rename_all "camelCase"] injects [@key "..."] on record fields before any
   deriver runs, so [ppx_deriving_yojson], [openapi_schema], [request_codec], [patch],
   and [request_decoder] all see the same wire names. *)
let apply_rename_all_to_declaration declaration =
  match rename_all_strategy declaration.ptype_attributes with
  | None -> declaration
  | Some (attr_loc, rename) -> (
      match declaration.ptype_kind with
      | Ptype_record fields ->
          let open Ast_builder.Default in
          let fields =
            List.map
              (fun field ->
                if has_attribute [ "key"; "header"; "decoder" ] field.pld_attributes
                then field
                else
                  let renamed = rename field.pld_name.txt in
                  if String.equal renamed field.pld_name.txt then field
                  else
                    let loc = field.pld_loc in
                    let key_attr =
                      {
                        attr_name = { txt = "key"; loc };
                        attr_payload = PStr [ pstr_eval ~loc (estring ~loc renamed) [] ];
                        attr_loc = loc;
                      }
                    in
                    { field with pld_attributes = field.pld_attributes @ [ key_attr ] })
              fields
          in
          let ptype_attributes =
            List.filter
              (fun a -> not (String.equal (attribute_name a) "openapi.rename_all"))
              declaration.ptype_attributes
          in
          { declaration with ptype_kind = Ptype_record fields; ptype_attributes }
      | _ ->
          Location.raise_errorf ~loc:attr_loc
            "openapi.rename_all: only record types are supported")

let yojson_name type_name suffix =
  if String.equal type_name "t" then suffix else type_name ^ "_" ^ suffix

let field_has_conversion field =
  has_attribute [ "parse"; "validate"; "wire" ] field.pld_attributes

let deriver_name_of_expr expr =
  match expr.pexp_desc with
  | Pexp_ident { txt = Lident name; _ } -> Some name
  | Pexp_apply ({ pexp_desc = Pexp_ident { txt = Lident name; _ }; _ }, _) -> Some name
  | _ -> None

let deriving_items_of_attr attr =
  match attr.attr_payload with
  | PStr [ { pstr_desc = Pstr_eval ({ pexp_desc = Pexp_tuple items; _ }, _); _ } ] ->
      Some items
  | PStr [ { pstr_desc = Pstr_eval (item, _); _ } ] -> Some [ item ]
  | _ -> None

let parse_deriver_expr ~loc source =
  match Parse.expression (Lexing.from_string source) with
  | expr -> { expr with pexp_loc = loc }

(* Self-contained [response_codec] and [request_codec]: inject the JSON and OpenAPI
   derivers automatically when the author did not list them explicitly, so one deriver
   name suffices on every DTO. *)
let expand_self_contained_derivers declaration =
  let open Ast_builder.Default in
  let has_conversions =
    match declaration.ptype_kind with
    | Ptype_record fields -> List.exists field_has_conversion fields
    | _ -> false
  in
  let existing_names =
    List.concat_map
      (fun attr ->
        if String.equal (attribute_name attr) "deriving" then
          match deriving_items_of_attr attr with
          | Some items -> List.filter_map deriver_name_of_expr items
          | None -> []
        else [])
      declaration.ptype_attributes
  in
  let has name = List.mem name existing_names in
  let has_to = has "yojson" || has "to_yojson" in
  let has_of = has "yojson" || has "of_yojson" in
  let has_schema = has "openapi_schema" in
  let ptype_attributes =
    List.map
      (fun attr ->
        if not (String.equal (attribute_name attr) "deriving") then attr
        else
          match deriving_items_of_attr attr with
          | None -> attr
          | Some items ->
              let loc = attr.attr_loc in
              let item_names = List.filter_map deriver_name_of_expr items in
              let extra =
                if List.mem "response_codec" item_names then
                  (if (not has_to) && not has_of then
                     [ parse_deriver_expr ~loc "yojson" ]
                   else
                     (if has_to then [] else [ parse_deriver_expr ~loc "to_yojson" ])
                     @ if has_of then [] else [ parse_deriver_expr ~loc "of_yojson" ])
                  @
                  if has_schema then []
                  else [ parse_deriver_expr ~loc "openapi_schema" ]
                else if List.mem "request_codec" item_names && not has_conversions then
                  (if has_to then [] else [ parse_deriver_expr ~loc "to_yojson" ])
                  @ (if has_of then []
                     else [ parse_deriver_expr ~loc "of_yojson { strict = true }" ])
                  @
                  if has_schema then []
                  else [ parse_deriver_expr ~loc "openapi_schema" ]
                else []
              in
              if extra = [] then attr
              else
                let all_items = extra @ items in
                let payload_expr =
                  match all_items with
                  | [ single ] -> single
                  | _ -> pexp_tuple ~loc all_items
                in
                { attr with attr_payload = PStr [ pstr_eval ~loc payload_expr [] ] })
      declaration.ptype_attributes
  in
  { declaration with ptype_attributes }

let rename_all_mapper =
  object
    inherit Ast_traverse.map as super

    method! type_declaration declaration =
      let declaration = super#type_declaration declaration in
      declaration |> apply_rename_all_to_declaration |> expand_self_contained_derivers
  end

let rename_all_structure structure = rename_all_mapper#structure structure

let () =
  Driver.register_transformation "openapi_rename_all"
    ~preprocess_impl:rename_all_structure

let expression_of_json ~loc json =
  let open Ast_builder.Default in
  pexp_apply ~loc
    (pexp_ident ~loc { txt = Longident.parse "Yojson.Safe.from_string"; loc })
    [ (Nolabel, estring ~loc (Yojson.Safe.to_string json)) ]

let generated_longident = function
  | Lident name -> Lident (name ^ "_openapi_schema")
  | Ldot (parent, name) -> Ldot (parent, name ^ "_openapi_schema")
  | Lapply _ -> invalid_arg "applied module paths are not supported"

let runtime_apply ~loc name arguments =
  Ast_builder.Default.pexp_apply ~loc
    (Ast_builder.Default.pexp_ident ~loc
       { txt = Longident.parse ("Openapi.Openapi_schema_runtime." ^ name); loc })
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

(* The concrete scalar a constraint applies to: under an [option] or a [Json_field.t],
   the type of the value itself. *)
let rec concrete_kind typ =
  match is_json_field_type typ with
  | Some item -> concrete_kind item
  | None -> (
      match typ.ptyp_desc with
      | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) -> concrete_kind item
      | Ptyp_constr ({ txt = Lident name; _ }, _) -> name
      | _ -> "custom")

(* [@check e] reads like the type it narrows, after ArkType: the field's type name is
   the subject, so [1 <= string <= 20] bounds a length, [0 <= int] a value, and
   [list <= 5] an item count. [string =~ "re"] is a pattern, ["a" || "b"] a closed set,
   and [&&] joins clauses. It compiles to JSON Schema keywords, which document the field
   and are what [request_codec] checks. *)
let check_constraints field =
  let loc = field.pld_loc in
  let kind = concrete_kind field.pld_type in
  let fail fmt = Location.raise_errorf ~loc ("[@check] on %s: " ^^ fmt) kind in
  let bounded, lower_key, upper_key =
    match kind with
    | "string" -> (`Integer, "minLength", "maxLength")
    | "int" | "int32" | "int64" | "nativeint" -> (`Integer, "minimum", "maximum")
    | "float" -> (`Float, "minimum", "maximum")
    | "list" | "array" -> (`Integer, "minItems", "maxItems")
    | _ -> (`None, "", "")
  in
  let number expression =
    match expression.pexp_desc with
    | Pexp_constant (Pconst_integer (text, None)) -> (
        match int_of_string_opt text with
        | Some n -> `Int n
        | None -> fail "%s is not an integer" text)
    | Pexp_constant (Pconst_float (text, None)) when bounded = `Float ->
        `Float (float_of_string text)
    | _ ->
        fail "a bound must be an integer%s literal"
          (if bounded = `Float then " or float" else "")
  in
  let is_subject expression =
    match expression.pexp_desc with
    | Pexp_ident { txt = Lident name; _ } -> String.equal name kind
    | _ -> false
  in
  (* [subject op n], normalized to an inclusive lower or upper bound. *)
  let bound op n =
    if bounded = `None then fail "bounds need a string, number, list, or array";
    let strict =
      match (n, bounded) with
      | `Int n, `Integer -> fun delta -> `Int (n + delta)
      | _ -> fun _ -> fail "use <= or >= (JSON Schema bounds here are inclusive)"
    in
    let keyword key = function
      | `Int n when n < 0 && lower_key <> "minimum" ->
          fail "a length or item count cannot be negative"
      | value -> (key, value)
    in
    match op with
    | ">=" -> [ keyword lower_key n ]
    | ">" -> [ keyword lower_key (strict 1) ]
    | "<=" -> [ keyword upper_key n ]
    | "<" -> [ keyword upper_key (strict (-1)) ]
    | "=" -> [ keyword lower_key n; keyword upper_key n ]
    | _ -> fail "unsupported operator %s" op
  in
  let flip = function
    | ">=" -> "<="
    | ">" -> "<"
    | "<=" -> ">="
    | "<" -> ">"
    | op -> op
  in
  let rec literals expression =
    match expression.pexp_desc with
    | Pexp_constant (Pconst_string (value, _, _)) -> [ `String value ]
    | Pexp_apply
        ( { pexp_desc = Pexp_ident { txt = Lident "||"; _ }; _ },
          [ (Nolabel, left); (Nolabel, right) ] ) ->
        literals left @ literals right
    | _ -> fail "a union is string literals joined by ||"
  in
  let rec clauses expression =
    let operator = function
      | { pexp_desc = Pexp_ident { txt = Lident op; _ }; _ } -> Some op
      | _ -> None
    in
    match expression.pexp_desc with
    | Pexp_apply (op, [ (Nolabel, left); (Nolabel, right) ]) -> (
        match (operator op, operator left, left.pexp_desc) with
        | Some "&&", _, _ -> clauses left @ clauses right
        | Some "||", _, _ ->
            if kind <> "string" then fail "a union of literals needs a string";
            [ ("enum", `List (literals expression)) ]
        | Some "=~", _, _ when is_subject left -> (
            if kind <> "string" then fail "a pattern needs a string";
            match right.pexp_desc with
            | Pexp_constant (Pconst_string (pattern, _, _)) ->
                [ ("pattern", `String pattern) ]
            | _ -> fail "a pattern is a string literal")
        (* [low <= subject <= high]: OCaml reads it as [(low <= subject) <= high]. *)
        | ( Some (("<" | "<=") as outer),
            _,
            Pexp_apply (inner, [ (Nolabel, low); (Nolabel, subject) ]) )
          when is_subject subject -> (
            match operator inner with
            | Some (("<" | "<=") as inner) ->
                bound (flip inner) (number low) @ bound outer (number right)
            | _ -> fail "a range is written low <= %s <= high" kind)
        | Some op, _, _ when is_subject left -> bound op (number right)
        | Some op, _, _ when is_subject right -> bound (flip op) (number left)
        | _ -> fail "expected a comparison with %s" kind)
    | Pexp_constant (Pconst_string _) ->
        if kind <> "string" then fail "a literal needs a string";
        [ ("enum", `List (literals expression)) ]
    | _ -> fail "expected a comparison with %s, a pattern, or a union" kind
  in
  match expression_attribute "check" field.pld_attributes with
  | None -> []
  | Some expression ->
      let constraints = clauses expression in
      List.iter
        (fun (key, _) ->
          if List.length (List.filter (fun (other, _) -> other = key) constraints) > 1
          then fail "%s is given twice" key)
        constraints;
      let as_float = function `Int n -> float_of_int n | `Float n -> n | _ -> nan in
      (match
         (List.assoc_opt lower_key constraints, List.assoc_opt upper_key constraints)
       with
      | Some low, Some high when as_float low > as_float high ->
          fail "unsatisfiable: no value is >= %s and <= %s" (Yojson.Safe.to_string low)
            (Yojson.Safe.to_string high)
      | _ -> ());
      constraints

(* A field's JSON Schema keywords: its [@check] rule plus the descriptive
   [@openapi.format] and [@openapi.description]. They are applied through
   [Openapi_schema_runtime.constrain], so a constraint on an [option] field lands on the
   concrete branch of its [anyOf]. *)
let field_constraints field =
  let describe attribute keyword =
    Option.map
      (fun value -> (keyword, `String value))
      (string_attribute attribute field.pld_attributes)
  in
  List.filter_map Fun.id
    [ describe "openapi.format" "format"; describe "openapi.description" "description" ]
  @ check_constraints field

let rec schema_expression core_type =
  let loc = core_type.ptyp_loc in
  match is_json_field_type core_type with
  | Some item -> runtime_call ~loc "nullable" [ schema_expression item ]
  | None -> (
      match core_type.ptyp_desc with
      | Ptyp_constr ({ txt = Lident ("string" | "bytes"); _ }, []) ->
          expression_of_json ~loc (assoc [ ("type", `String "string") ])
      | Ptyp_constr ({ txt = Lident ("int" | "int32" | "int64" | "nativeint"); _ }, [])
        ->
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
          Ast_builder.Default.pexp_ident ~loc
            { txt = generated_longident identifier; loc }
      | Ptyp_constr (_, _ :: _) ->
          Location.raise_errorf ~loc
            "openapi_schema: parameterized named types are not supported"
      | _ -> Location.raise_errorf ~loc "openapi_schema: unsupported field type")

let record_schema_expression ~loc ?component fields =
  let open Ast_builder.Default in
  let property field =
    let name =
      Option.value ~default:field.pld_name.txt
        (string_attribute "key" field.pld_attributes)
    in
    let schema =
      match expression_attribute "openapi.wire_schema" field.pld_attributes with
      | Some base ->
          let rec wrap typ =
            match is_json_field_type typ with
            | Some item -> runtime_call ~loc "nullable" [ wrap item ]
            | None -> (
                match typ.ptyp_desc with
                | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ])
                  when has_attribute [ "patch.non_null" ] field.pld_attributes ->
                    wrap item
                | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) ->
                    runtime_call ~loc "nullable" [ wrap item ]
                | Ptyp_constr ({ txt = Lident ("list" | "array"); _ }, [ item ]) ->
                    runtime_call ~loc "array" [ wrap item ]
                | _ -> base)
          in
          wrap field.pld_type
      | None -> (
          match field.pld_type.ptyp_desc with
          | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ])
            when has_attribute [ "patch.non_null" ] field.pld_attributes ->
              schema_expression item
          | _ -> schema_expression field.pld_type)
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
  List.concat_map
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
      let name = declaration.ptype_name.txt in
      let primary =
        Ast_builder.Default.pstr_value ~loc Nonrecursive
          [
            Ast_builder.Default.value_binding ~loc
              ~pat:(Ast_builder.Default.pvar ~loc (generated_name name))
              ~expr:expression;
          ]
      in
      if String.equal name "t" then
        [
          primary;
          Ast_builder.Default.pstr_value ~loc Nonrecursive
            [
              Ast_builder.Default.value_binding ~loc
                ~pat:(Ast_builder.Default.pvar ~loc "openapi_schema")
                ~expr:(Ast_builder.Default.evar ~loc (generated_name name));
            ];
        ]
      else [ primary ])
    declarations

let () =
  Deriving.add "openapi_schema"
    ~str_type_decl:(Deriving.Generator.V2.make_noarg structure)
  |> Deriving.ignore

(* [response_codec] and [request_codec] emit the framework adapters for a DTO that has
   already derived [to_yojson], [of_yojson], and [openapi_schema]. A codec works in both
   directions, for a server and a client, so it needs both: deriving it from the same
   type declaration means the encoder, the decoder, and the schema cannot drift apart. *)

let response_codec_structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  let open Ast_builder.Default in
  List.map
    (fun declaration ->
      let name = declaration.ptype_name.txt in
      let codec_name =
        if String.equal name "t" then "response_codec" else name ^ "_response"
      in
      let expr =
        pexp_apply ~loc
          (pexp_ident ~loc
             { txt = Longident.parse "Orest_web.Api_codec.Response.make"; loc })
          [
            (Labelled "encode", evar ~loc (yojson_name name "to_yojson"));
            (Labelled "decode", evar ~loc (yojson_name name "of_yojson"));
            (Labelled "schema", evar ~loc (generated_name name));
          ]
      in
      pstr_value ~loc Nonrecursive
        [ value_binding ~loc ~pat:(pvar ~loc codec_name) ~expr ])
    declarations

(* Request constraints reuse the schema attributes; no second validation vocabulary.
   [<name>_codec] is a ready codec value; a rule that spans fields, or a conversion into
   an application type, is added with [Api_codec.Request.and_then]. *)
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
  | _ when Option.is_some (is_json_field_type typ) ->
      let item = Option.get (is_json_field_type typ) in
      pexp_match ~loc value
        [
          case
            ~lhs:
              (ppat_construct ~loc
                 { txt = Longident.parse "Orest_web.Json_field.Value"; loc }
                 (Some (pvar ~loc "item")))
            ~guard:None
            ~rhs:(constraint_json ~loc item (evar ~loc "item"));
          case ~lhs:(ppat_any ~loc) ~guard:None ~rhs:(pexp_variant ~loc "Null" None);
        ]
  | _ ->
      Location.raise_errorf ~loc:typ.ptyp_loc
        "request_codec: constraints require a string, number, option, list, or array \
         field"

let checked_validator ~loc ~type_name ~next fields =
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
              match is_json_field_type field.pld_type with
              | Some _ -> runtime_call ~loc "nullable" [ schema ]
              | None -> (
                  match field.pld_type.ptyp_desc with
                  | Ptyp_constr ({ txt = Lident "option"; _ }, _) ->
                      runtime_call ~loc "nullable" [ schema ]
                  | _ -> schema)
            in
            Some
              (pexp_tuple ~loc
                 [
                   estring ~loc name; schema; constraint_json ~loc field.pld_type value;
                 ]))
      fields
  in
  match checks with
  | [] -> next
  | _ ->
      let check =
        pexp_apply ~loc
          (pexp_ident ~loc
             { txt = Longident.parse "Orest_web.Api_codec.Request.check_fields"; loc })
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
                (pexp_apply ~loc next [ (Nolabel, evar ~loc "value") ]) );
          ]
      in
      pexp_fun ~loc Nolabel None
        (ppat_constraint ~loc (pvar ~loc "value")
           (ptyp_constr ~loc { txt = Lident type_name; loc } []))
        body

(* A request record whose fields carry [@parse f] or [@validate f] is the value the
   handler receives, and its wire form is generated as [<name>_wire]: the same record
   with each such field a [string] on the wire (under its [option] or [list]), deriving
   its own JSON conversion and schema. Decoding the JSON is structural (a [400]); the
   conversion runs in the codec's validation stage, so a field that does not parse is a
   [422] naming the field, and independent field errors accumulate.

   [@parse f] takes a domain parser, [f : string -> ('a, string) result]. [@validate f]
   takes a field rule that names its own errors, [f : field:string -> string -> 'a
   Validation.t], such as one built with [Validation.string]. *)

type conversion = Parse of expression | Validate of expression | Wire of Longident.t

let wire_attribute attributes =
  List.find_map
    (fun attribute ->
      if String.equal (attribute_name attribute) "wire" then
        match attribute.attr_payload with
        | PStr
            [
              {
                pstr_desc =
                  Pstr_eval
                    ({ pexp_desc = Pexp_construct ({ txt = mod_; _ }, None); _ }, _);
                _;
              };
            ] ->
            Some mod_
        | _ ->
            Location.raise_errorf ~loc:attribute.attr_loc
              "[@wire] takes a module path such as [@wire Entry_kind]"
      else None)
    attributes

let field_conversion field =
  let attributes = field.pld_attributes in
  match
    ( expression_attribute "parse" attributes,
      expression_attribute "validate" attributes,
      wire_attribute attributes )
  with
  | None, None, None -> None
  | Some parse, None, None -> Some (Parse parse)
  | None, Some validate, None -> Some (Validate validate)
  | None, None, Some mod_ -> Some (Wire mod_)
  | _ ->
      Location.raise_errorf ~loc:field.pld_loc
        "request_codec: field %s may carry at most one of [@parse], [@validate], or \
         [@wire]"
        field.pld_name.txt

type shape =
  | Plain
  | Optional
  | Listed
  | Optional_listed
  | Json_field
  | Json_field_listed

let field_shape field =
  let reject () =
    Location.raise_errorf ~loc:field.pld_loc
      "request_codec: a parsed field is a value, an option, a list, or a Json_field.t"
  in
  let inner_shape ~plain ~listed item =
    match item.ptyp_desc with
    | Ptyp_constr ({ txt = Lident "list"; _ }, [ _ ]) -> listed
    | Ptyp_constr ({ txt = Lident "array"; _ }, _) -> reject ()
    | _ -> plain
  in
  match is_json_field_type field.pld_type with
  | Some item -> inner_shape ~plain:Json_field ~listed:Json_field_listed item
  | None -> (
      match field.pld_type.ptyp_desc with
      | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) ->
          inner_shape ~plain:Optional ~listed:Optional_listed item
      | Ptyp_constr ({ txt = Lident "list"; _ }, [ _ ]) -> Listed
      | Ptyp_constr ({ txt = Lident "array"; _ }, _) -> reject ()
      | _ -> Plain)

let wire_field ~loc field =
  let open Ast_builder.Default in
  let strip_conversion attrs =
    List.filter
      (fun attribute ->
        not (List.mem (attribute_name attribute) [ "parse"; "validate"; "wire" ]))
      attrs
  in
  let string_wire_type () =
    let string = ptyp_constr ~loc { txt = Lident "string"; loc } [] in
    let wrap container inner =
      ptyp_constr ~loc { txt = Longident.parse container; loc } [ inner ]
    in
    match field_shape field with
    | Plain -> string
    | Optional -> wrap "option" string
    | Listed -> wrap "list" string
    | Optional_listed -> wrap "option" (wrap "list" string)
    | Json_field -> wrap "Orest_web.Json_field.t" string
    | Json_field_listed -> wrap "Orest_web.Json_field.t" (wrap "list" string)
  in
  match field_conversion field with
  | None -> field
  | Some (Validate _) ->
      (* [@validate] validates the field's existing JSON wire type (string, int, etc.)
         without forcing it to string. *)
      { field with pld_attributes = strip_conversion field.pld_attributes }
  | Some (Parse _) ->
      {
        field with
        pld_type = string_wire_type ();
        pld_attributes = strip_conversion field.pld_attributes;
      }
  | Some (Wire mod_) ->
      let schema_ident =
        pexp_ident ~loc { txt = Ldot (mod_, "t_openapi_schema"); loc }
      in
      let wire_schema_attr =
        {
          attr_name = { txt = "openapi.wire_schema"; loc };
          attr_payload = PStr [ pstr_eval ~loc schema_ident [] ];
          attr_loc = loc;
        }
      in
      {
        field with
        pld_type = string_wire_type ();
        pld_attributes = strip_conversion field.pld_attributes @ [ wire_schema_attr ];
      }

let conversion_expression ~loc field conversion value =
  let open Ast_builder.Default in
  let key =
    Option.value ~default:field.pld_name.txt
      (string_attribute "key" field.pld_attributes)
  in
  let validation name =
    pexp_ident ~loc { txt = Longident.parse ("Orest_web.Validation." ^ name); loc }
  in
  let json_field_traverse =
    pexp_ident ~loc { txt = Longident.parse "Orest_web.Json_field.traverse"; loc }
  in
  let labelled_field = (Labelled "field", estring ~loc key) in
  let wire_parser mod_ =
    pexp_fun ~loc Nolabel None (pvar ~loc "s")
      (pexp_apply ~loc
         (pexp_ident ~loc { txt = Ldot (mod_, "of_yojson"); loc })
         [ (Nolabel, pexp_variant ~loc "String" (Some (evar ~loc "s"))) ])
  in
  let conversion =
    match conversion with
    | Parse parse -> `Parse parse
    | Wire mod_ -> `Parse (wire_parser mod_)
    | Validate rule -> `Validate rule
  in
  match (conversion, field_shape field) with
  | `Parse parse, Plain ->
      pexp_apply ~loc (validation "parsed")
        [ labelled_field; (Nolabel, parse); (Nolabel, value) ]
  | `Parse parse, Optional ->
      pexp_apply ~loc
        (validation "optional_parsed")
        [ labelled_field; (Nolabel, parse); (Nolabel, value) ]
  | `Parse parse, Listed ->
      pexp_apply ~loc (validation "parsed_list")
        [ labelled_field; (Nolabel, parse); (Nolabel, value) ]
  | `Parse parse, Optional_listed ->
      pexp_apply ~loc (validation "optional")
        [
          ( Nolabel,
            pexp_apply ~loc (validation "parsed_list")
              [ labelled_field; (Nolabel, parse) ] );
          (Nolabel, value);
        ]
  | `Parse parse, Json_field ->
      pexp_apply ~loc json_field_traverse
        [
          ( Nolabel,
            pexp_apply ~loc (validation "parsed") [ labelled_field; (Nolabel, parse) ]
          );
          (Nolabel, value);
        ]
  | `Parse parse, Json_field_listed ->
      pexp_apply ~loc json_field_traverse
        [
          ( Nolabel,
            pexp_apply ~loc (validation "parsed_list")
              [ labelled_field; (Nolabel, parse) ] );
          (Nolabel, value);
        ]
  | `Validate rule, Plain -> pexp_apply ~loc rule [ labelled_field; (Nolabel, value) ]
  | `Validate rule, Optional ->
      pexp_apply ~loc (validation "optional")
        [ (Nolabel, pexp_apply ~loc rule [ labelled_field ]); (Nolabel, value) ]
  | `Validate rule, Json_field ->
      pexp_apply ~loc json_field_traverse
        [ (Nolabel, pexp_apply ~loc rule [ labelled_field ]); (Nolabel, value) ]
  | `Validate _, (Listed | Optional_listed | Json_field_listed) ->
      Location.raise_errorf ~loc:field.pld_loc
        "request_codec: [@validate] on a list is not supported; use [@parse]"

(* [fun (value : <name>_wire) -> let+ … and+ … in { … } : <name>], over the fields
   that convert; the others are copied. *)
let conversion_function ~loc ~type_name ~wire_name fields =
  let open Ast_builder.Default in
  let syntax name =
    pexp_ident ~loc
      { txt = Longident.parse ("Orest_web.Validation.Syntax." ^ name); loc }
  in
  let variable field = "field_" ^ field.pld_name.txt in
  let read field =
    pexp_field ~loc (evar ~loc "value") { txt = Lident field.pld_name.txt; loc }
  in
  let converted =
    List.filter_map
      (fun field ->
        Option.map
          (fun conversion ->
            (field, conversion_expression ~loc field conversion (read field)))
          (field_conversion field))
      fields
  in
  let combined, pattern =
    match converted with
    | [] -> invalid_arg "conversion_function: no converted field"
    | (first, expression) :: rest ->
        List.fold_left
          (fun (combined, pattern) (field, expression) ->
            ( pexp_apply ~loc (syntax "and+")
                [ (Nolabel, combined); (Nolabel, expression) ],
              ppat_tuple ~loc [ pattern; pvar ~loc (variable field) ] ))
          (expression, pvar ~loc (variable first))
          rest
  in
  let record =
    pexp_constraint ~loc
      (pexp_record ~loc
         (List.map
            (fun field ->
              ( { txt = Lident field.pld_name.txt; loc },
                if Option.is_some (field_conversion field) then
                  evar ~loc (variable field)
                else read field ))
            fields)
         None)
      (ptyp_constr ~loc { txt = Lident type_name; loc } [])
  in
  pexp_fun ~loc Nolabel None
    (ppat_constraint ~loc (pvar ~loc "value")
       (ptyp_constr ~loc { txt = Lident wire_name; loc } []))
    (pexp_apply ~loc (syntax "let+")
       [ (Nolabel, combined); (Nolabel, pexp_fun ~loc Nolabel None pattern record) ])

let wire_deriving ~loc =
  match
    Parse.implementation
      (Lexing.from_string
         "type t = { x : int } [@@deriving to_yojson, of_yojson { strict = true }, \
          openapi_schema]")
  with
  | [ { pstr_desc = Pstr_type (_, [ declaration ]); _ } ] ->
      declaration.ptype_attributes
  | _ ->
      Location.raise_errorf ~loc "request_codec: invalid internal deriving declaration"

let request_codec_structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  let open Ast_builder.Default in
  let codec ~name ~wire_name ~fields ~next =
    let codec_name =
      if String.equal name "t" then "request_codec" else name ^ "_codec"
    in
    let body =
      pexp_apply ~loc
        (pexp_ident ~loc
           { txt = Longident.parse "Orest_web.Api_codec.Request.make"; loc })
        [
          (Labelled "decode", evar ~loc (yojson_name wire_name "of_yojson"));
          (Labelled "encode", evar ~loc (yojson_name wire_name "to_yojson"));
          (Labelled "schema", evar ~loc (generated_name wire_name));
          (Labelled "validate", checked_validator ~loc ~type_name:wire_name ~next fields);
        ]
    in
    pstr_value ~loc Nonrecursive
      [ value_binding ~loc ~pat:(pvar ~loc codec_name) ~expr:body ]
  in
  List.concat_map
    (fun declaration ->
      let name = declaration.ptype_name.txt in
      let fields =
        match declaration.ptype_kind with Ptype_record fields -> fields | _ -> []
      in
      if not (List.exists (fun field -> Option.is_some (field_conversion field)) fields)
      then
        [
          codec ~name ~wire_name:name ~fields
            ~next:
              (pexp_ident ~loc
                 { txt = Longident.parse "Orest_web.Validation.valid"; loc });
        ]
      else begin
        if declaration.ptype_params <> [] then
          Location.raise_errorf ~loc:declaration.ptype_loc
            "request_codec: type parameters are not supported";
        let wire_name = name ^ "_wire" in
        let wire_fields = List.map (wire_field ~loc) fields in
        let component =
          List.filter
            (fun attribute ->
              String.equal (attribute_name attribute) "openapi.component")
            declaration.ptype_attributes
        in
        let next = conversion_function ~loc ~type_name:name ~wire_name fields in
        [
          pstr_type ~loc Recursive
            [
              {
                declaration with
                ptype_name = { txt = wire_name; loc };
                ptype_kind = Ptype_record wire_fields;
                ptype_manifest = None;
                ptype_attributes = wire_deriving ~loc @ component;
              };
            ];
          codec ~name ~wire_name ~fields:wire_fields ~next;
        ]
      end)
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

let encoder_expression typ =
  Ast_builder.Default.pexp_extension ~loc:typ.ptyp_loc
    ({ txt = "ppx_deriving_yojson.derive.to_yojson"; loc = typ.ptyp_loc }, PTyp typ)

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
      let has_conversions =
        List.exists (fun field -> Option.is_some (field_conversion field)) fields
      in
      let string_type = ptyp_constr ~loc { txt = Lident "string"; loc } [] in
      let fields =
        List.map
          (fun field ->
            let nullable, item =
              match field.pld_type.ptyp_desc with
              | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) -> (true, item)
              | _ -> (false, field.pld_type)
            in
            let wire_item =
              match field_conversion field with
              | None | Some (Validate _) -> item
              | Some (Parse _ | Wire _) -> (
                  match item.ptyp_desc with
                  | Ptyp_constr ({ txt = Lident "list"; _ }, [ _ ]) ->
                      ptyp_constr ~loc { txt = Lident "list"; loc } [ string_type ]
                  | _ -> string_type)
            in
            let typ =
              ptyp_constr ~loc
                {
                  txt =
                    Longident.parse
                      (if nullable then "Orest_web.Json_field.t" else "option");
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
                         (if nullable then "Orest_web.Json_field.of_yojson"
                          else "Orest_web.Json_field.present_of_yojson");
                     loc;
                   })
                [ (Nolabel, decoder_expression wire_item) ]
            in
            let encoder =
              pexp_apply ~loc
                (pexp_ident ~loc
                   {
                     txt =
                       Longident.parse
                         (if nullable then "Orest_web.Json_field.to_yojson"
                          else "Orest_web.Json_field.present_to_yojson");
                     loc;
                   })
                [ (Nolabel, encoder_expression wire_item) ]
            in
            let default =
              pexp_construct ~loc
                {
                  txt =
                    Longident.parse
                      (if nullable then "Orest_web.Json_field.Absent" else "None");
                  loc;
                }
                None
            in
            let attrs =
              List.filter
                (fun a ->
                  not
                    (List.mem (attribute_name a)
                       [ "default"; "openapi.required"; "of_yojson"; "to_yojson" ]))
                field.pld_attributes
            in
            {
              field with
              pld_type = typ;
              pld_attributes =
                (attrs
                @ [
                    attribute "default" default;
                    attribute "of_yojson" decoder;
                    attribute "to_yojson" encoder;
                  ]
                @ if nullable then [] else [ attribute "patch.non_null" (eunit ~loc) ]);
            })
          fields
      in
      let deriving_source =
        if has_conversions then "type t = { x : int } [@@deriving request_codec]"
        else
          "type t = { x : int } [@@deriving to_yojson, of_yojson { strict = true }, \
           openapi_schema, request_codec]"
      in
      let deriving =
        match Parse.implementation (Lexing.from_string deriving_source) with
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
            let nullable = Option.is_some (is_json_field_type field.pld_type) in
            let changed =
              if nullable then
                pexp_apply ~loc
                  (pexp_ident ~loc
                     { txt = Longident.parse "Orest_web.Json_field.to_option"; loc })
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

(* [request_decoder] derives a query and header decoder from a record, one input per
   field, each attached to its own field's getter, so the decoder round-trips by
   construction: the hand-written [let+ … and+] form needs a test to catch a getter
   attached to another field of the same type.

   A field's shape picks the input: [t option] is optional, [t list] is a repeated query
   parameter, [t [@default e]] is optional with a fallback, and plain [t] is required.
   [@key "name"] renames it on the wire, [@header "Name"] reads a header instead of the
   query, and [@openapi.description] documents it. [@codec e] is its [Scalar_codec.t],
   inferred for [string], [int], [int32], [int64], [float], and [bool]. [@decoder e]
   reads the field with a whole [('a, 'a) Request_decoder.t] instead, to compose a value
   that spans several inputs. *)

let decoder_ident ~loc name =
  Ast_builder.Default.pexp_ident ~loc
    { txt = Longident.parse ("Orest_web.Request_decoder." ^ name); loc }

let scalar_codec ~loc field core_type =
  match expression_attribute "codec" field.pld_attributes with
  | Some codec -> codec
  | None -> (
      match core_type.ptyp_desc with
      | Ptyp_constr
          ( {
              txt =
                Lident
                  (("string" | "int" | "int32" | "int64" | "float" | "bool") as name);
              _;
            },
            [] ) ->
          Ast_builder.Default.pexp_ident ~loc
            { txt = Longident.parse ("Orest_web.Scalar_codec." ^ name); loc }
      | _ ->
          Location.raise_errorf ~loc:field.pld_loc
            "request_decoder: field %s needs [@codec <Scalar_codec.t>]; only string, \
             int, int32, int64, float, and bool are inferred"
            field.pld_name.txt)

let field_input ~loc field =
  let open Ast_builder.Default in
  let attributes = field.pld_attributes in
  let reject_with what =
    List.iter (fun name ->
        if has_attribute [ name ] attributes then
          Location.raise_errorf ~loc:field.pld_loc
            "request_decoder: field %s has [@%s] and [@%s]; a whole decoder names its \
             own inputs"
            field.pld_name.txt what name)
  in
  match expression_attribute "decoder" attributes with
  | Some decoder ->
      reject_with "decoder"
        [ "codec"; "key"; "header"; "default"; "openapi.description" ];
      decoder
  | None -> (
      let header =
        if has_attribute [ "header" ] attributes then
          match string_attribute "header" attributes with
          | Some name -> Some name
          | None ->
              Location.raise_errorf ~loc:field.pld_loc
                "request_decoder: [@header] takes the header name, as [@header \
                 \"X-Name\"]"
        else None
      in
      let name =
        match header with
        | Some name -> name
        | None ->
            Option.value ~default:field.pld_name.txt (string_attribute "key" attributes)
      in
      if Option.is_some header && has_attribute [ "key" ] attributes then
        Location.raise_errorf ~loc:field.pld_loc
          "request_decoder: field %s names its header in [@header]; drop [@key]"
          field.pld_name.txt;
      let location = if Option.is_some header then "header" else "query" in
      let input kind core_type =
        pexp_apply ~loc
          (decoder_ident ~loc (kind ^ "_" ^ location))
          ((match string_attribute "openapi.description" attributes with
             | None -> []
             | Some description ->
                 [ (Labelled "description", estring ~loc description) ])
          @ [
              (Labelled "name", estring ~loc name);
              (Nolabel, scalar_codec ~loc field core_type);
            ])
      in
      let default = expression_attribute "default" attributes in
      let no_default shape =
        if Option.is_some default then
          Location.raise_errorf ~loc:field.pld_loc
            "request_decoder: field %s is %s, so [@default] has no effect"
            field.pld_name.txt shape
      in
      match field.pld_type.ptyp_desc with
      | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) ->
          no_default "an option";
          input "optional" item
      | Ptyp_constr ({ txt = Lident "list"; _ }, [ item ]) ->
          no_default "a list";
          if Option.is_some header then
            Location.raise_errorf ~loc:field.pld_loc
              "request_decoder: a repeated header is not supported";
          input "repeated" item
      | _ -> (
          match default with
          | None -> input "required" field.pld_type
          | Some fallback ->
              pexp_apply ~loc
                (decoder_ident ~loc "default")
                [ (Nolabel, fallback); (Nolabel, input "optional" field.pld_type) ]))

let request_decoder_expression ~loc ~type_name fields =
  let open Ast_builder.Default in
  let record_type = ptyp_constr ~loc { txt = Lident type_name; loc } [] in
  let syntax name =
    pexp_ident ~loc
      { txt = Longident.parse ("Orest_web.Request_decoder.Syntax." ^ name); loc }
  in
  let variable field = "field_" ^ field.pld_name.txt in
  let fielded field =
    let getter =
      pexp_fun ~loc Nolabel None
        (ppat_constraint ~loc (pvar ~loc "value") record_type)
        (pexp_field ~loc (evar ~loc "value") { txt = Lident field.pld_name.txt; loc })
    in
    pexp_apply ~loc (decoder_ident ~loc "field")
      [ (Nolabel, getter); (Nolabel, field_input ~loc field) ]
  in
  match fields with
  | [] -> Location.raise_errorf ~loc "request_decoder: expected a record with fields"
  | first :: rest ->
      let combined, pattern =
        List.fold_left
          (fun (decoder, pattern) field ->
            ( pexp_apply ~loc (syntax "and+")
                [ (Nolabel, decoder); (Nolabel, fielded field) ],
              ppat_tuple ~loc [ pattern; pvar ~loc (variable field) ] ))
          (fielded first, pvar ~loc (variable first))
          rest
      in
      let record =
        pexp_constraint ~loc
          (pexp_record ~loc
             (List.map
                (fun field ->
                  ({ txt = Lident field.pld_name.txt; loc }, evar ~loc (variable field)))
                fields)
             None)
          record_type
      in
      pexp_constraint ~loc
        (pexp_apply ~loc (syntax "let+")
           [ (Nolabel, combined); (Nolabel, pexp_fun ~loc Nolabel None pattern record) ])
        (ptyp_constr ~loc
           { txt = Longident.parse "Orest_web.Request_decoder.t"; loc }
           [ record_type; record_type ])

let request_decoder_structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  let open Ast_builder.Default in
  List.map
    (fun declaration ->
      let type_name = declaration.ptype_name.txt in
      if declaration.ptype_params <> [] then
        Location.raise_errorf ~loc:declaration.ptype_loc
          "request_decoder: type parameters are not supported";
      let fields =
        match declaration.ptype_kind with
        | Ptype_record fields -> fields
        | _ ->
            Location.raise_errorf ~loc:declaration.ptype_loc
              "request_decoder: expected a record of query and header inputs"
      in
      pstr_value ~loc Nonrecursive
        [
          value_binding ~loc
            ~pat:(pvar ~loc (type_name ^ "_decoder"))
            ~expr:(request_decoder_expression ~loc ~type_name fields);
        ])
    declarations

let () =
  Deriving.add "request_decoder"
    ~str_type_decl:(Deriving.Generator.V2.make_noarg request_decoder_structure)
  |> Deriving.ignore

(* [form_codec] derives a bidirectional [Form_decoder.t] and [Api_codec.Request.t] from
   a record: scalar fields use [Scalar_codec.t], [Form_data.file] fields become file
   inputs, and one declaration owns parsing, accumulating 422 validation, client
   encoding, and OpenAPI schema generation. *)

let is_form_file_type = function
  | {
      ptyp_desc =
        Ptyp_constr
          ( {
              txt =
                ( Ldot (Lident "Form_data", "file")
                | Ldot (Ldot (Lident "Orest_web", "Form_data"), "file") );
              _;
            },
            [] );
      _;
    } ->
      true
  | _ -> false

let form_decoder_ident ~loc name =
  Ast_builder.Default.pexp_ident ~loc
    { txt = Longident.parse ("Orest_web.Form_decoder." ^ name); loc }

let form_field_input ~loc field =
  let open Ast_builder.Default in
  let attributes = field.pld_attributes in
  let name =
    Option.value ~default:field.pld_name.txt (string_attribute "key" attributes)
  in
  let description_arg =
    match string_attribute "openapi.description" attributes with
    | None -> []
    | Some description -> [ (Labelled "description", estring ~loc description) ]
  in
  let media_type_arg =
    match string_attribute "openapi.contentMediaType" attributes with
    | None -> []
    | Some mt -> [ (Labelled "content_media_type", estring ~loc mt) ]
  in
  let default = expression_attribute "default" attributes in
  let no_default shape =
    if Option.is_some default then
      Location.raise_errorf ~loc:field.pld_loc
        "form_codec: field %s is %s, so [@default] has no effect" field.pld_name.txt
        shape
  in
  let file_input kind =
    pexp_apply ~loc
      (form_decoder_ident ~loc (kind ^ "_file"))
      (description_arg @ media_type_arg @ [ (Nolabel, estring ~loc name) ])
  in
  let scalar_input kind core_type =
    pexp_apply ~loc
      (form_decoder_ident ~loc (kind ^ "_field"))
      (description_arg
      @ [
          (Labelled "name", estring ~loc name);
          (Nolabel, scalar_codec ~loc field core_type);
        ])
  in
  match field.pld_type.ptyp_desc with
  | Ptyp_constr ({ txt = Lident "option"; _ }, [ item ]) ->
      no_default "an option";
      if is_form_file_type item then file_input "optional"
      else scalar_input "optional" item
  | Ptyp_constr ({ txt = Lident "list"; _ }, [ item ]) ->
      no_default "a list";
      if is_form_file_type item then file_input "repeated"
      else scalar_input "repeated" item
  | _ when is_form_file_type field.pld_type ->
      no_default "a file";
      file_input "required"
  | _ -> (
      match default with
      | None -> scalar_input "required" field.pld_type
      | Some fallback ->
          pexp_apply ~loc
            (form_decoder_ident ~loc "default")
            [ (Nolabel, fallback); (Nolabel, scalar_input "optional" field.pld_type) ])

let form_decoder_expression ~loc ~type_name fields =
  let open Ast_builder.Default in
  let record_type = ptyp_constr ~loc { txt = Lident type_name; loc } [] in
  let syntax name =
    pexp_ident ~loc
      { txt = Longident.parse ("Orest_web.Form_decoder.Syntax." ^ name); loc }
  in
  let variable field = "field_" ^ field.pld_name.txt in
  let fielded field =
    let getter =
      pexp_fun ~loc Nolabel None
        (ppat_constraint ~loc (pvar ~loc "value") record_type)
        (pexp_field ~loc (evar ~loc "value") { txt = Lident field.pld_name.txt; loc })
    in
    pexp_apply ~loc
      (form_decoder_ident ~loc "field")
      [ (Nolabel, getter); (Nolabel, form_field_input ~loc field) ]
  in
  match fields with
  | [] -> Location.raise_errorf ~loc "form_codec: expected a record with fields"
  | first :: rest ->
      let combined, pattern =
        List.fold_left
          (fun (decoder, pattern) field ->
            ( pexp_apply ~loc (syntax "and+")
                [ (Nolabel, decoder); (Nolabel, fielded field) ],
              ppat_tuple ~loc [ pattern; pvar ~loc (variable field) ] ))
          (fielded first, pvar ~loc (variable first))
          rest
      in
      let record =
        pexp_constraint ~loc
          (pexp_record ~loc
             (List.map
                (fun field ->
                  ({ txt = Lident field.pld_name.txt; loc }, evar ~loc (variable field)))
                fields)
             None)
          record_type
      in
      pexp_constraint ~loc
        (pexp_apply ~loc (syntax "let+")
           [ (Nolabel, combined); (Nolabel, pexp_fun ~loc Nolabel None pattern record) ])
        (ptyp_constr ~loc
           { txt = Longident.parse "Orest_web.Form_decoder.t"; loc }
           [ record_type; record_type ])

let form_codec_structure ~ctxt (_recursive, declarations) =
  let loc = Expansion_context.Deriver.derived_item_loc ctxt in
  let open Ast_builder.Default in
  List.concat_map
    (fun declaration ->
      let type_name = declaration.ptype_name.txt in
      if declaration.ptype_params <> [] then
        Location.raise_errorf ~loc:declaration.ptype_loc
          "form_codec: type parameters are not supported";
      let fields =
        match declaration.ptype_kind with
        | Ptype_record fields -> fields
        | _ ->
            Location.raise_errorf ~loc:declaration.ptype_loc
              "form_codec: expected a record of form fields"
      in
      let decoder_name =
        if String.equal type_name "t" then "form_decoder"
        else type_name ^ "_form_decoder"
      in
      let codec_name =
        if String.equal type_name "t" then "form_codec" else type_name ^ "_form_codec"
      in
      let component_arg =
        match string_attribute "openapi.component" declaration.ptype_attributes with
        | None -> []
        | Some name -> [ (Labelled "component", estring ~loc name) ]
      in
      [
        pstr_value ~loc Nonrecursive
          [
            value_binding ~loc ~pat:(pvar ~loc decoder_name)
              ~expr:(form_decoder_expression ~loc ~type_name fields);
          ];
        pstr_value ~loc Nonrecursive
          [
            value_binding ~loc ~pat:(pvar ~loc codec_name)
              ~expr:
                (pexp_apply ~loc
                   (form_decoder_ident ~loc "to_request_codec")
                   (component_arg @ [ (Nolabel, evar ~loc decoder_name) ]));
          ];
      ])
    declarations

let () =
  Deriving.add "form_codec"
    ~str_type_decl:(Deriving.Generator.V2.make_noarg form_codec_structure)
  |> Deriving.ignore

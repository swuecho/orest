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

(* An attribute that nothing reads is dropped without a word, so a misspelled [@check]
   would remove a field's validation. OCaml cannot tell a misspelling from another ppx's
   attribute; these derivers can, because each reads a closed set. On a type that derives
   any of them, an attribute is an error when

   - it is in this ppx's namespaces ([openapi.], [patch.]) and no deriver here reads it;
   - it is a near miss of a name one of them reads; or
   - every deriver on the type is known here, so nobody else could read it.

   Any other name belongs to someone else: another deriver on the type, or, when it is
   dotted ([yojson.key]), the ppx it names. *)
type attribute_set = {
  on_field : string list;
  on_constructor : string list;
  on_type : string list;
}

let json_attributes =
  {
    on_field = [ "key"; "default"; "to_yojson"; "of_yojson"; "encoding" ];
    on_constructor = [ "name" ];
    on_type = [];
  }

let schema_attributes =
  {
    on_field =
      [
        "check";
        "openapi.description";
        "openapi.format";
        "openapi.brand";
        "openapi.required";
        "openapi.wire_schema";
      ]
      @ json_attributes.on_field;
    on_constructor = "openapi.name" :: json_attributes.on_constructor;
    on_type = [ "openapi.component"; "openapi.rename_all" ];
  }

let request_attributes =
  {
    schema_attributes with
    on_field = [ "parse"; "validate"; "wire" ] @ schema_attributes.on_field;
  }

let input_attributes on_field =
  {
    on_field = [ "key"; "default"; "codec"; "openapi.description" ] @ on_field;
    on_constructor = [];
    on_type = [ "openapi.component"; "openapi.rename_all" ];
  }

let own_derivers =
  [
    ("openapi_schema", schema_attributes);
    ("response_codec", schema_attributes);
    ("request_codec", request_attributes);
    ( "patch",
      {
        request_attributes with
        on_type = "patch.component" :: request_attributes.on_type;
      } );
    ("request_decoder", input_attributes [ "header"; "decoder" ]);
    ("form_codec", input_attributes [ "openapi.contentMediaType" ]);
  ]

let json_derivers = [ "yojson"; "to_yojson"; "of_yojson" ]

let compiler_attributes =
  [
    "deriving";
    "deriving_inline";
    "deprecated";
    "alert";
    "warning";
    "warnerror";
    "boxed";
    "unboxed";
    "immediate";
    "immediate64";
  ]

(* Edits that turn one name into the other, a swap of neighbours counting as one. *)
let edit_distance a b =
  let n = String.length a and m = String.length b in
  let d = Array.make_matrix (n + 1) (m + 1) 0 in
  for i = 0 to n do
    for j = 0 to m do
      d.(i).(j) <-
        (if i = 0 then j
         else if j = 0 then i
         else
           let cost = if a.[i - 1] = b.[j - 1] then 0 else 1 in
           let best =
             min (min (d.(i - 1).(j) + 1) (d.(i).(j - 1) + 1)) (d.(i - 1).(j - 1) + cost)
           in
           if i > 1 && j > 1 && a.[i - 1] = b.[j - 2] && a.[i - 2] = b.[j - 1] then
             min best (d.(i - 2).(j - 2) + 1)
           else best)
    done
  done;
  d.(n).(m)

let closest_attribute name known =
  let near candidate =
    let allowed = if String.length candidate <= 4 then 1 else 2 in
    let distance = edit_distance name candidate in
    if distance <= allowed then Some (distance, candidate) else None
  in
  if List.mem ("openapi." ^ name) known then Some ("openapi." ^ name)
  else
    match List.sort compare (List.filter_map near known) with
    | (_, candidate) :: _ -> Some candidate
    | [] -> None

let check_attributes declaration =
  let derivers =
    List.concat_map
      (fun attribute ->
        if String.equal (attribute_name attribute) "deriving" then
          List.filter_map deriver_name_of_expr
            (Option.value ~default:[] (deriving_items_of_attr attribute))
        else [])
      declaration.ptype_attributes
  in
  let own = List.filter (fun name -> List.mem_assoc name own_derivers) derivers in
  let closed =
    List.for_all (fun name -> List.mem name own || List.mem name json_derivers) derivers
  in
  let check ~sigil select attributes =
    let known =
      List.concat_map (fun name -> select (List.assoc name own_derivers)) own
      |> List.sort_uniq String.compare
    in
    let reject attribute =
      let name = attribute_name attribute in
      let ours =
        String.starts_with ~prefix:"openapi." name
        || String.starts_with ~prefix:"patch." name
      in
      let foreign = String.contains name '.' && not ours in
      if not (List.mem name known || List.mem name compiler_attributes || foreign) then
        let show name = Printf.sprintf "[%s%s]" sigil name in
        match closest_attribute name known with
        | Some candidate ->
            Location.raise_errorf ~loc:attribute.attr_loc
              "unknown attribute %s; did you mean %s?" (show name) (show candidate)
        | None when ours || closed ->
            Location.raise_errorf ~loc:attribute.attr_loc
              "%s has no effect here: %s does not read it%s" (show name)
              (String.concat ", " own)
              (if known = [] then ""
               else "; it reads " ^ String.concat ", " (List.map show known))
        | None -> ()
    in
    List.iter reject attributes
  in
  if own <> [] then begin
    let check_field field =
      check ~sigil:"@" (fun set -> set.on_field) field.pld_attributes
    in
    check ~sigil:"@@" (fun set -> set.on_type) declaration.ptype_attributes;
    match declaration.ptype_kind with
    | Ptype_record fields -> List.iter check_field fields
    | Ptype_variant constructors ->
        List.iter
          (fun constructor ->
            check ~sigil:"@" (fun set -> set.on_constructor) constructor.pcd_attributes;
            match constructor.pcd_args with
            | Pcstr_record fields -> List.iter check_field fields
            | Pcstr_tuple _ -> ())
          constructors
    | Ptype_abstract | Ptype_open -> ()
  end

let rename_all_mapper =
  object
    inherit Ast_traverse.map as super

    method! type_declaration declaration =
      let declaration = super#type_declaration declaration in
      check_attributes declaration;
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

(* [@check "..."] takes an ArkType definition (https://arktype.io) of the field's value
   and lowers it to JSON Schema keywords, which document the field and are what
   [request_codec] checks before the handler runs. The OCaml type already says what the
   value is, so the definition must agree with it and only narrows it:

   {v
   definition := branch ("|" branch)*       a union of literals only (an [enum])
   branch     := term ("&" term)*           an intersection
   term       := subject [op limit]         string >= 1, number < 10, string[] <= 5
               | limit lop subject lop limit   1 <= string <= 20   (lop: < <=)
               | "number" "%" divisor       number % 2
               | "/" regex "/"              /^[a-z]+$/
               | 'literal' | "literal" | n  'draft', 3
   subject    := string | number | keyword | item "[]"
   v}

   The grammar, its semantics, and its errors are documented in
   docs/product/check-syntax.md. *)

type check_token =
  | Word of string
  | Number of string
  | Literal of string
  | Regex of string
  | Symbol of string

let check_fail ~loc text fmt =
  Location.raise_errorf ~loc ("[@check \"%s\"]: " ^^ fmt) text

let check_tokens ~loc text =
  let fail fmt = check_fail ~loc text fmt in
  let length = String.length text in
  let rec skip index =
    if
      index < length
      && (text.[index] = ' ' || text.[index] = '\t' || text.[index] = '\n')
    then skip (index + 1)
    else index
  in
  let take_while start predicate =
    let rec go index =
      if index < length && predicate text.[index] then go (index + 1) else index
    in
    go start
  in
  let is_word c =
    c = '_' || c = '.'
    || ('a' <= c && c <= 'z')
    || ('A' <= c && c <= 'Z')
    || ('0' <= c && c <= '9')
  in
  let is_digit c = '0' <= c && c <= '9' in
  let rec tokens index =
    let index = skip index in
    if index >= length then []
    else
      let c = text.[index] in
      if c = '\'' || c = '"' then
        match String.index_from_opt text (index + 1) c with
        | None -> fail "unterminated string literal"
        | Some close ->
            Literal (String.sub text (index + 1) (close - index - 1))
            :: tokens (close + 1)
      else if c = '/' then (
        let rec close position =
          if position >= length then fail "unterminated regex: expected a closing /"
          else if text.[position] = '\\' then close (position + 2)
          else if text.[position] = '/' then position
          else close (position + 1)
        in
        let stop = close (index + 1) in
        if stop + 1 < length && is_word text.[stop + 1] then
          fail "regex flags are not supported; write the case variants into the pattern";
        Regex (String.sub text (index + 1) (stop - index - 1)) :: tokens (stop + 1))
      else if is_digit c || (c = '-' && index + 1 < length && is_digit text.[index + 1])
      then
        let stop = take_while (index + 1) (fun c -> is_digit c || c = '.') in
        Number (String.sub text index (stop - index)) :: tokens stop
      else if is_word c then
        let stop = take_while index is_word in
        let word = String.sub text index (stop - index) in
        if stop + 1 < length && text.[stop] = '[' && text.[stop + 1] = ']' then
          Word (word ^ "[]") :: tokens (stop + 2)
        else Word word :: tokens stop
      else
        let two = if index + 1 < length then String.sub text index 2 else "" in
        match two with
        | "<=" | ">=" | "==" -> Symbol two :: tokens (index + 2)
        | _ -> (
            match c with
            | '<' | '>' | '&' | '|' | '%' ->
                Symbol (String.make 1 c) :: tokens (index + 1)
            | _ -> fail "unexpected character %C" c)
  in
  tokens 0

(* ArkType's string keywords that only accept or reject: (keyword, format, what a value
   must be, pattern). Each pattern is ocaml-re Perl syntax and valid ECMA-262, with no
   lookaround or backreferences; test/check_attribute_test.ml pins each one with values
   it must accept and reject. *)
let check_string_keywords =
  let hex = "[0-9A-Fa-f]" in
  let octet = {|(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])|} in
  let ipv4 = Printf.sprintf {|(%s\.){3}%s|} octet octet in
  let h = hex ^ "{1,4}" in
  let ipv6 =
    String.concat "|"
      [
        Printf.sprintf "(%s:){7}%s" h h;
        Printf.sprintf "(%s:){1,7}:" h;
        Printf.sprintf "(%s:){1,6}:%s" h h;
        Printf.sprintf "(%s:){1,5}(:%s){1,2}" h h;
        Printf.sprintf "(%s:){1,4}(:%s){1,3}" h h;
        Printf.sprintf "(%s:){1,3}(:%s){1,4}" h h;
        Printf.sprintf "(%s:){1,2}(:%s){1,5}" h h;
        Printf.sprintf "%s:(:%s){1,6}" h h;
        Printf.sprintf ":((:%s){1,7}|:)" h;
        Printf.sprintf "(%s:){6}%s" h ipv4;
        Printf.sprintf "::([Ff]{4}(:0{1,4})?:)?%s" ipv4;
        Printf.sprintf "(%s:){1,4}:%s" h ipv4;
      ]
  in
  let date = {|[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])|} in
  let time =
    {|[Tt ]([01][0-9]|2[0-3]):[0-5][0-9](:[0-5][0-9](\.[0-9]+)?)?([Zz]|[+-]([01][0-9]|2[0-3]):?[0-5][0-9])?|}
  in
  let iso = Printf.sprintf "^%s(%s)?$" date time in
  let uuid version =
    Printf.sprintf "^%s{8}-%s{4}-%s%s{3}-[89ABab]%s{3}-%s{12}$" hex hex version hex hex
      hex
  in
  [
    ( "string.email",
      Some "email",
      "an email address",
      {|^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$|} );
    ( "string.uuid",
      Some "uuid",
      "a UUID",
      Printf.sprintf "^%s{8}-%s{4}-%s{4}-%s{4}-%s{12}$" hex hex hex hex hex );
  ]
  @ List.map
      (fun v -> ("string.uuid.v" ^ v, Some "uuid", "a version " ^ v ^ " UUID", uuid v))
      [ "1"; "2"; "3"; "4"; "5"; "6"; "7"; "8" ]
  @ [
      ( "string.url",
        Some "uri",
        "a URL",
        {|^[A-Za-z][A-Za-z0-9+.-]*://[^\s/?#]+[^\s]*$|} );
      ("string.ip", None, "an IP address", Printf.sprintf "^(%s|%s)$" ipv4 ipv6);
      ("string.ip.v4", Some "ipv4", "an IPv4 address", Printf.sprintf "^%s$" ipv4);
      ("string.ip.v6", Some "ipv6", "an IPv6 address", Printf.sprintf "^(%s)$" ipv6);
      ("string.date", None, "an ISO 8601 date", iso);
      ("string.date.iso", None, "an ISO 8601 date", iso);
      ( "string.date.epoch",
        None,
        "an integer string representing a safe Unix timestamp",
        (* JavaScript's Date range: |ms| <= 8640000000000000. *)
        {|^(0|-?([1-9][0-9]{0,14}|[1-7][0-9]{15}|8[0-5][0-9]{14}|86[0-3][0-9]{13}|8640000000000000))$|}
      );
      ("string.alpha", None, "only letters", {|^[A-Za-z]*$|});
      ("string.alphanumeric", None, "only letters and digits", {|^[A-Za-z0-9]*$|});
      ("string.digits", None, "only digits", {|^[0-9]*$|});
      ("string.hex", None, "hex characters", {|^[0-9A-Fa-f]+$|});
      ( "string.base64",
        Some "byte",
        "base64-encoded",
        {|^([A-Za-z0-9+/]{4})*([A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$|} );
      ( "string.base64.url",
        None,
        "base64url-encoded",
        {|^([A-Za-z0-9_-]{4})*([A-Za-z0-9_-]{2}(==)?|[A-Za-z0-9_-]{3}=?)?$|} );
      ("string.integer", None, "a well-formed integer string", {|^(0|-?[1-9][0-9]*)$|});
      ( "string.numeric",
        None,
        "a well-formed numeric string",
        {|^-?(0|[1-9][0-9]*)(\.[0-9]+)?$|} );
      ( "string.semver",
        None,
        "a semantic version",
        {|^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$|}
      );
      ("string.trim.preformatted", None, "trimmed", {|^(\S([\s\S]*\S)?)?$|});
      ("string.lower.preformatted", None, "only lowercase", {|^[^A-Z]*$|});
      ("string.upper.preformatted", None, "only uppercase", {|^[^a-z]*$|});
      ("string.capitalize.preformatted", None, "capitalized", {|^([^a-z][\s\S]*)?$|});
    ]

let check_number_keywords = [ "number.integer"; "number.safe"; "number.epoch" ]
let check_morphs = [ "trim"; "lower"; "upper"; "capitalize"; "normalize" ]

(* A bound side: the limit, as written, and whether it excludes the limit itself. *)
type check_bound = { limit : float; json : Yojson.Safe.t; exclusive : bool }

let check_constraints field =
  match
    List.find_opt
      (fun attribute -> String.equal (attribute_name attribute) "check")
      field.pld_attributes
  with
  | None -> []
  | Some attribute -> (
      let text, loc =
        match attribute.attr_payload with
        | PStr
            [
              {
                pstr_desc =
                  Pstr_eval
                    ({ pexp_desc = Pexp_constant (Pconst_string (text, loc, _)); _ }, _);
                _;
              };
            ] ->
            (text, loc)
        | _ ->
            Location.raise_errorf ~loc:attribute.attr_loc
              "[@check] takes an ArkType definition as a string: [@check \"string >= \
               1\"]"
      in
      let fail fmt = check_fail ~loc text fmt in
      let kind = concrete_kind field.pld_type in
      let item_kind =
        let rec item typ =
          match is_json_field_type typ with
          | Some inner -> item inner
          | None -> (
              match typ.ptyp_desc with
              | Ptyp_constr ({ txt = Lident "option"; _ }, [ inner ]) -> item inner
              | Ptyp_constr ({ txt = Lident ("list" | "array"); _ }, [ inner ]) ->
                  concrete_kind inner
              | _ -> "custom")
        in
        item field.pld_type
      in
      (* What the field's OCaml type is, in ArkType's words. *)
      let ark_of = function
        | "string" -> Some "string"
        | "int" | "int32" | "int64" | "nativeint" | "float" -> Some "number"
        | "bool" -> Some "boolean"
        | _ -> None
      in
      let measure, expected =
        match kind with
        | "string" -> (`Length, "string")
        | "int" | "int32" | "int64" | "nativeint" -> (`Integer, "number")
        | "float" -> (`Number, "number")
        | "list" | "array" ->
            (`Items, Option.value ~default:"unknown" (ark_of item_kind) ^ "[]")
        | other ->
            fail
              "[@check] narrows a string, int, float, list, or array field; this field \
               is %s"
              other
      in
      let subject word =
        let base =
          match String.index_opt word '.' with
          | Some dot -> String.sub word 0 dot
          | None -> word
        in
        let matches =
          String.equal word expected
          || (measure = `Items && word = "unknown[]")
          || (String.equal base expected && String.contains word '.')
        in
        if not matches then
          if String.ends_with ~suffix:"[]" word && String.contains word '.' then
            fail "constraints on array items are not supported; only the item count"
          else
            fail "this field is %s, so its subject is %s, not %s"
              (match kind with "list" | "array" -> item_kind ^ " " ^ kind | k -> k)
              expected word;
        if String.contains word '.' then
          let leaf =
            String.sub word
              (String.rindex word '.' + 1)
              (String.length word - String.rindex word '.' - 1)
          in
          if List.mem leaf check_morphs || leaf = "parse" then
            let preformatted = word ^ ".preformatted" in
            fail
              "%s is an ArkType morph: it changes the value, and [@check] only accepts \
               or rejects one. %s"
              word
              (if
                 List.exists
                   (fun (name, _, _, _) -> name = preformatted)
                   check_string_keywords
               then "To require input that is already in that form, use " ^ preformatted
               else "Use [@validate] or [@parse] for a conversion")
          else if
            not
              (List.exists (fun (name, _, _, _) -> name = word) check_string_keywords
              || List.mem word check_number_keywords)
          then
            fail "unknown keyword %s; [@check] knows %s" word
              (String.concat ", "
                 (List.map (fun (name, _, _, _) -> name) check_string_keywords
                 @ check_number_keywords))
      in
      let lower = ref None and upper = ref None in
      let divisor = ref None and literals = ref [] and patterns = ref [] in
      let limit text =
        match measure with
        | `Length | `Items -> (
            match int_of_string_opt text with
            | Some n when n >= 0 ->
                { limit = float_of_int n; json = `Int n; exclusive = false }
            | _ ->
                fail "%s limit is a non-negative integer, not %s"
                  (if measure = `Length then "a length" else "an item count")
                  text)
        | `Integer | `Number -> (
            match (int_of_string_opt text, float_of_string_opt text) with
            | Some n, _ -> { limit = float_of_int n; json = `Int n; exclusive = false }
            | None, Some f when Float.is_finite f ->
                { limit = f; json = `Float f; exclusive = false }
            | _ -> fail "%s is not a number" text)
      in
      (* Intersecting a bound keeps the tighter one, as ArkType does. *)
      let tighten cell compare bound =
        match !cell with
        | Some current
          when compare current.limit bound.limit > 0
               || (current.limit = bound.limit && current.exclusive) ->
            ()
        | _ -> cell := Some bound
      in
      let add_bound op bound =
        let exclusive = { bound with exclusive = true } in
        match op with
        | ">=" -> tighten lower compare bound
        | ">" -> tighten lower compare exclusive
        | "<=" -> tighten upper (fun a b -> compare b a) bound
        | "<" -> tighten upper (fun a b -> compare b a) exclusive
        | "==" ->
            if measure = `Integer || measure = `Number then
              fail
                "== is an exact length or item count; a number is a literal: write %s"
                (Yojson.Safe.to_string bound.json);
            tighten lower compare bound;
            tighten upper (fun a b -> compare b a) bound
        | op -> fail "%s is not a comparator" op
      in
      let within limit =
        add_bound ">="
          { limit = float_of_int (-limit); json = `Int (-limit); exclusive = false };
        add_bound "<="
          { limit = float_of_int limit; json = `Int limit; exclusive = false }
      in
      let keyword word =
        match
          List.find_opt (fun (name, _, _, _) -> name = word) check_string_keywords
        with
        | Some (_, format, description, pattern) ->
            patterns := (pattern, format, Some description) :: !patterns
        | None -> (
            match word with
            | "number.integer" ->
                if measure = `Number then
                  divisor := Some (match !divisor with Some d -> d | None -> 1)
            | "number.safe" -> within 9007199254740991
            | "number.epoch" ->
                (* JavaScript's Date range, in milliseconds. *)
                if measure = `Number then
                  divisor := Some (match !divisor with Some d -> d | None -> 1);
                within 8640000000000000
            | _ -> ())
      in
      let literal token =
        match (token, measure) with
        | Literal value, `Length -> `String value
        | Number value, `Integer -> (
            match int_of_string_opt value with
            | Some n -> `Int n
            | None -> fail "%s is not an int literal" value)
        | Number value, `Number -> `Float (float_of_string value)
        | (Literal _ | Number _), _ ->
            fail "a literal must be a value of the field's type (%s)" expected
        | _ -> fail "expected a literal"
      in
      let flip = function
        | ">" -> "<"
        | ">=" -> "<="
        | "<" -> ">"
        | "<=" -> ">="
        | op -> op
      in
      let is_comparator op = List.mem op [ "<"; "<="; ">"; ">="; "==" ] in
      let term = function
        | Regex pattern :: rest ->
            (match Re.Perl.re pattern with
            | (_ : Re.t) -> ()
            | exception (Re.Perl.Parse_error | Re.Perl.Not_supported) ->
                fail
                  "/%s/ is not a supported regex (ocaml-re's Perl syntax: no \
                   lookaround or backreferences)"
                  pattern);
            patterns := (pattern, None, None) :: !patterns;
            rest
        | Number low :: Symbol lop :: Word word :: rest when is_comparator lop -> (
            subject word;
            keyword word;
            match rest with
            | Symbol rop :: Number high :: rest when is_comparator rop ->
                if not (List.mem lop [ "<"; "<=" ] && List.mem rop [ "<"; "<=" ]) then
                  fail "a range is written with < or <= on both sides: %s < %s < %s" low
                    word high;
                add_bound (flip lop) (limit low);
                add_bound rop (limit high);
                rest
            | _ ->
                fail "a left bound needs a right bound; write %s %s %s" word (flip lop)
                  low)
        | Word word :: Symbol "%" :: rest -> (
            subject word;
            keyword word;
            if measure <> `Integer && measure <> `Number then fail "%% divides a number";
            match rest with
            | Number text :: rest -> (
                match int_of_string_opt text with
                | Some d when d > 0 ->
                    let rec gcd a b = if b = 0 then a else gcd b (a mod b) in
                    divisor :=
                      Some (match !divisor with Some e -> e / gcd e d * d | None -> d);
                    rest
                | _ -> fail "a divisor is a positive integer, not %s" text)
            | _ -> fail "%% needs a divisor: number %% 2")
        | Word word :: Symbol op :: Number text :: rest when is_comparator op ->
            subject word;
            keyword word;
            add_bound op (limit text);
            rest
        | Word word :: rest ->
            subject word;
            if not (String.contains word '.') then
              fail "%s alone adds no constraint; the OCaml type already says it" word;
            keyword word;
            rest
        | ((Literal _ | Number _) as token) :: rest ->
            literals := literal token :: !literals;
            rest
        | Symbol op :: _ -> fail "unexpected %s" op
        | [] -> fail "expected a constraint"
      in
      let rec branch tokens =
        let rest = term tokens in
        match rest with Symbol "&" :: rest -> branch rest | rest -> rest
      in
      let rec definition tokens branches =
        let before = List.length !literals in
        let rest = branch tokens in
        let branches = (List.length !literals - before) :: branches in
        match rest with
        | Symbol "|" :: rest -> definition rest branches
        | [] -> branches
        | token :: _ ->
            fail "unexpected %s"
              (match token with
              | Word w | Number w -> w
              | Literal l -> "'" ^ l ^ "'"
              | Regex r -> "/" ^ r ^ "/"
              | Symbol s -> s)
      in
      let tokens = check_tokens ~loc text in
      let branches = definition tokens [] in
      let constrained =
        !lower <> None || !upper <> None || !divisor <> None || !patterns <> []
      in
      if !literals <> [] && (constrained || List.exists (fun n -> n <> 1) branches) then
        fail "literals combine only with other literals, by |";
      if !literals = [] && List.length branches > 1 then
        fail "a union of constraints is not supported; | joins literals only";
      (* An empty intersection is an error where it is written, as in ArkType. *)
      (match (!lower, !upper) with
      | Some low, Some high ->
          let empty =
            match measure with
            | `Integer | `Length | `Items ->
                let low =
                  if low.exclusive then Float.floor low.limit +. 1.
                  else Float.ceil low.limit
                in
                let high =
                  if high.exclusive then Float.ceil high.limit -. 1.
                  else Float.floor high.limit
                in
                low > high
            | `Number ->
                low.limit > high.limit
                || (low.limit = high.limit && (low.exclusive || high.exclusive))
          in
          let show side b =
            Printf.sprintf "%s %s"
              (if b.exclusive then side else side ^ "=")
              (Yojson.Safe.to_string b.json)
          in
          if empty then
            fail "the intersection of %s and %s is unsatisfiable%s" (show ">" low)
              (show "<" high)
              (if measure = `Integer then " for an int" else "")
      | _ -> ());
      let lower_key, upper_key =
        match measure with
        | `Length -> ("minLength", "maxLength")
        | `Items -> ("minItems", "maxItems")
        | `Integer | `Number -> ("minimum", "maximum")
      in
      let side key exclusive_key shift = function
        | None -> []
        | Some { json; exclusive = false; _ } -> [ (key, json) ]
        | Some { json = `Int n; exclusive = true; _ }
          when measure <> `Integer && measure <> `Number ->
            [ (key, `Int (n + shift)) ]
        | Some { json; _ } -> [ (exclusive_key, json) ]
      in
      side lower_key "exclusiveMinimum" 1 !lower
      @ side upper_key "exclusiveMaximum" (-1) !upper
      @ (match !divisor with Some d -> [ ("multipleOf", `Int d) ] | None -> [])
      @ (match List.rev !literals with
        | [] -> []
        | values -> [ ("enum", `List values) ])
      @
      match List.rev !patterns with
      | [] -> []
      | patterns ->
          [
            ( "allOf",
              `List
                (List.map
                   (fun (pattern, format, description) ->
                     `Assoc
                       (("pattern", `String pattern)
                        :: Option.to_list
                             (Option.map (fun f -> ("format", `String f)) format)
                       @ Option.to_list
                           (Option.map
                              (fun d -> ("description", `String d))
                              description)))
                   patterns) );
          ])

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

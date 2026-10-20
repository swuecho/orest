open Ppxlib

let attribute_name attribute = attribute.attr_name.txt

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

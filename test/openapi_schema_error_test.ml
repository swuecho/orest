open OUnit2

let rejects source =
  let core_type = Ppxlib.Parse.core_type (Lexing.from_string source) in
  try
    ignore (Ppx_openapi_schema.schema_expression core_type);
    false
  with Ppxlib.Location.Error _ -> true

let test_parameterized_type _ =
  assert_bool "parameterized named types should produce a located PPX error"
    (rejects "(string, int) result")

let test_tuple_type _ =
  assert_bool "tuples should produce a located PPX error" (rejects "string * int")

let test_constraints _ =
  let rejects source =
    let declarations = Ppxlib.Parse.implementation (Lexing.from_string source) in
    match declarations with
    | [
     {
       pstr_desc =
         Ppxlib.Pstr_type (_, [ { ptype_kind = Ppxlib.Ptype_record [ field ]; _ } ]);
       _;
     };
    ] -> (
        try
          Ppx_openapi_schema.validate_constraints field
            (Ppx_openapi_schema.field_constraints field);
          false
        with Ppxlib.Location.Error _ -> true)
    | _ -> assert_failure "invalid test declaration"
  in
  List.iter
    (fun source -> assert_bool source (rejects source))
    [
      "type t = { n : int [@openapi.minLength \"1\"] }";
      "type t = { n : string [@openapi.minLength \"-1\"] }";
      "type t = { n : int [@openapi.min \"10\"] [@openapi.max \"2\"] }";
      "type t = { n : int [@openapi.min \"wrong\"] }";
      "type t = { n : string [@openapi.pattern \".*\"] }";
    ]

let suite =
  "openapi-schema-errors"
  >::: [
         "parameterized type" >:: test_parameterized_type;
         "tuple type" >:: test_tuple_type;
         "invalid constraints" >:: test_constraints;
       ]

let () = run_test_tt_main suite

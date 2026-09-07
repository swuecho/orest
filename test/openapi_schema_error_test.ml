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

let suite =
  "openapi-schema-errors"
  >::: [
         "parameterized type" >:: test_parameterized_type;
         "tuple type" >:: test_tuple_type;
       ]

let () = run_test_tt_main suite

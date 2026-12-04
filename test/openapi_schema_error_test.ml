(* PPX compile errors, and the JSON Schema keywords each [@check] rule produces. *)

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
          ignore (Ppx_openapi_schema.field_constraints field);
          false
        with Ppxlib.Location.Error _ -> true)
    | _ -> assert_failure "invalid test declaration"
  in
  List.iter
    (fun source -> assert_bool source (rejects source))
    [
      (* the subject must name the field's type *)
      "type t = { n : int [@check string >= 1] }";
      "type t = { n : int option [@check list <= 1] }";
      (* lengths and counts are not negative *)
      "type t = { n : string [@check string >= -1] }";
      "type t = { n : string list [@check list <= -1] }";
      (* an empty range, including after normalizing a strict bound *)
      "type t = { n : int [@check 10 <= int <= 2] }";
      "type t = { n : int [@check int > 3 && int < 4] }";
      (* a bound given twice *)
      "type t = { n : int [@check int >= 1 && int >= 2] }";
      (* bounds are literals of the subject's kind *)
      "type t = { n : int [@check int >= max_int] }";
      "type t = { n : int [@check int >= 1.5] }";
      "type t = { n : float [@check float > 0.0] }";
      (* a range is written low <= subject <= high *)
      "type t = { n : int [@check 10 >= int >= 2] }";
      (* patterns and literal unions need a string *)
      "type t = { n : int [@check int =~ \"1\"] }";
      "type t = { n : int [@check \"a\" || \"b\"] }";
      "type t = { n : string [@check \"a\" || 1] }";
      (* bounds need a bounded type *)
      "type t = { n : bool [@check bool >= 1] }";
      "type t = { n : string [@check string] }";
    ];
  let accepts source expected =
    match Ppxlib.Parse.implementation (Lexing.from_string source) with
    | [
     {
       pstr_desc =
         Ppxlib.Pstr_type (_, [ { ptype_kind = Ppxlib.Ptype_record [ field ]; _ } ]);
       _;
     };
    ] ->
        assert_equal
          ~printer:(fun c -> Yojson.Safe.to_string (`Assoc c))
          expected
          (Ppx_openapi_schema.field_constraints field)
    | _ -> assert_failure "invalid test declaration"
  in
  accepts "type t = { n : string [@check 1 <= string <= 20] }"
    [ ("minLength", `Int 1); ("maxLength", `Int 20) ];
  accepts "type t = { n : int option [@check 0 < int < 10] }"
    [ ("minimum", `Int 1); ("maximum", `Int 9) ];
  accepts "type t = { n : int [@check -5 <= int] }" [ ("minimum", `Int (-5)) ];
  accepts "type t = { n : int [@check 3 >= int] }" [ ("maximum", `Int 3) ];
  accepts "type t = { n : float [@check 0.5 <= float <= 1] }"
    [ ("minimum", `Float 0.5); ("maximum", `Int 1) ];
  accepts "type t = { n : string [@check string = 8] }"
    [ ("minLength", `Int 8); ("maxLength", `Int 8) ];
  accepts "type t = { n : string array [@check 1 <= array] }" [ ("minItems", `Int 1) ];
  accepts
    "type t = { n : string [@check \"a\" || \"b\" || \"c\"] [@openapi.description \
     \"d\"] }"
    [
      ("description", `String "d");
      ("enum", `List [ `String "a"; `String "b"; `String "c" ]);
    ];
  accepts "type t = { n : string [@check string <= 9 && string =~ \"^x\"] }"
    [ ("maxLength", `Int 9); ("pattern", `String "^x") ]

let test_request_decoder _ =
  let rejects source =
    match Ppxlib.Parse.implementation (Lexing.from_string source) with
    | [
     {
       pstr_desc =
         Ppxlib.Pstr_type (_, [ { ptype_kind = Ppxlib.Ptype_record fields; _ } ]);
       _;
     };
    ] -> (
        try
          ignore
            (Ppx_openapi_schema.request_decoder_expression ~loc:Ppxlib.Location.none
               ~type_name:"t" fields);
          false
        with Ppxlib.Location.Error _ -> true)
    | _ -> assert_failure "invalid test declaration"
  in
  List.iter
    (fun source -> assert_bool source (rejects source))
    [
      "type t = { n : Kind.t }";
      "type t = { n : int option [@default 1] }";
      "type t = { n : string list [@default []] }";
      "type t = { n : string list [@header \"X-N\"] }";
      "type t = { n : string [@header] }";
      "type t = { n : string [@header \"X-N\"] [@key \"n\"] }";
      "type t = { n : Page.t [@decoder page] [@key \"p\"] }";
      "type t = { n : Page.t [@decoder page] [@default Page.zero] }";
    ];
  assert_bool "inferred and explicit codecs are accepted"
    (not (rejects "type t = { a : int64; b : Kind.t [@codec kind]; c : bool option }"))

let test_parsed_fields _ =
  let rejects source =
    match Ppxlib.Parse.implementation (Lexing.from_string source) with
    | [
     {
       pstr_desc =
         Ppxlib.Pstr_type (_, [ { ptype_kind = Ppxlib.Ptype_record fields; _ } ]);
       _;
     };
    ] -> (
        try
          ignore
            (Ppx_openapi_schema.conversion_function ~loc:Ppxlib.Location.none
               ~type_name:"t" ~wire_name:"t_wire" fields);
          false
        with Ppxlib.Location.Error _ -> true)
    | _ -> assert_failure "invalid test declaration"
  in
  List.iter
    (fun source -> assert_bool source (rejects source))
    [
      "type t = { n : Slug.t [@parse Slug.parse] [@validate check] }";
      "type t = { n : string list [@validate check] }";
      "type t = { n : string list option [@validate check] }";
      "type t = { n : Slug.t array [@parse Slug.parse] }";
      "type t = { n : Slug.t [@parse] }";
    ];
  assert_bool "parsed values, options, lists, and Json_field.t are accepted"
    (not
       (rejects
          "type t = { a : Slug.t [@parse Slug.parse]; b : string option [@validate \
           check]; c : Slug.t list [@parse Slug.parse]; d : Slug.t Json_field.t \
           [@parse Slug.parse]; e : string Json_field.t [@validate check]; f : Slug.t \
           list option [@parse Slug.parse]; g : int }"))

let test_rename_all_errors _ =
  let rejects source =
    let structure = Ppxlib.Parse.implementation (Lexing.from_string source) in
    try
      ignore (Ppx_openapi_schema.rename_all_structure structure);
      false
    with Ppxlib.Location.Error _ -> true
  in
  List.iter
    (fun source -> assert_bool source (rejects source))
    [
      "type t = { created_at : string } [@@openapi.rename_all \"kebab\"]";
      "type t = { created_at : string } [@@openapi.rename_all]";
      "type t = A | B [@@openapi.rename_all \"camelCase\"]";
    ];
  assert_bool "camelCase on a record is accepted"
    (not
       (rejects "type t = { created_at : string } [@@openapi.rename_all \"camelCase\"]"))

let suite =
  "openapi-schema-errors"
  >::: [
         "parameterized type" >:: test_parameterized_type;
         "tuple type" >:: test_tuple_type;
         "invalid constraints" >:: test_constraints;
         "request decoder errors" >:: test_request_decoder;
         "parsed field errors" >:: test_parsed_fields;
         "rename_all errors" >:: test_rename_all_errors;
       ]

let () = run_test_tt_main suite

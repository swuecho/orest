open OUnit2

let assert_valid schema value =
  match Json_schema.validate ~schema value with
  | Ok () -> ()
  | Error errors ->
      assert_failure
        (Format.asprintf "%a"
           (Format.pp_print_list
              ~pp_sep:(fun formatter () -> Format.fprintf formatter "; ")
              Json_schema.pp_error)
           errors)

let assert_invalid ?(expected = []) schema value =
  match Json_schema.validate ~schema value with
  | Ok () -> assert_failure "expected the value to be invalid"
  | Error errors ->
      let messages =
        List.map
          (fun (error : Json_schema.error) -> error.path ^ ": " ^ error.message)
          errors
      in
      if expected <> [] then assert_equal expected messages

let string_schema = `Assoc [ ("type", `String "string") ]

let object_schema =
  `Assoc
    [
      ("type", `String "object");
      ( "properties",
        `Assoc
          [
            ("id", `Assoc [ ("type", `String "string") ]);
            ( "count",
              `Assoc
                [
                  ("type", `String "integer"); ("minimum", `Int 0); ("maximum", `Int 10);
                ] );
            ( "role",
              `Assoc
                [
                  ("type", `String "string");
                  ("enum", `List [ `String "owner"; `String "member" ]);
                ] );
            ("tags", `Assoc [ ("type", `String "array"); ("items", string_schema) ]);
          ] );
      ("required", `List [ `String "id"; `String "count" ]);
      ("additionalProperties", `Bool false);
    ]

let nullable schema =
  `Assoc [ ("anyOf", `List [ schema; `Assoc [ ("type", `String "null") ] ]) ]

let variant_schema =
  `Assoc
    [
      ( "oneOf",
        `List
          [
            `Assoc
              [
                ("type", `String "array");
                ( "prefixItems",
                  `List
                    [
                      `Assoc [ ("const", `String "Point") ];
                      `Assoc [ ("type", `String "integer") ];
                    ] );
                ("minItems", `Int 2);
                ("maxItems", `Int 2);
              ];
            `Assoc
              [
                ("type", `String "array");
                ("prefixItems", `List [ `Assoc [ ("const", `String "Origin") ] ]);
                ("minItems", `Int 1);
                ("maxItems", `Int 1);
              ];
          ] );
    ]

let test_scalar_types _ =
  assert_valid string_schema (`String "x");
  assert_invalid
    ~expected:[ "$: must be a string, not an integer" ]
    string_schema (`Int 1);
  assert_valid (`Assoc [ ("type", `String "integer") ]) (`Int 3);
  (* A float with no fractional part is an integer in JSON Schema. *)
  assert_valid (`Assoc [ ("type", `String "integer") ]) (`Float 3.);
  assert_invalid (`Assoc [ ("type", `String "integer") ]) (`Float 3.5)

let test_required_and_additional _ =
  assert_valid object_schema (`Assoc [ ("id", `String "1"); ("count", `Int 2) ]);
  assert_invalid ~expected:[ "$.count: is required" ] object_schema
    (`Assoc [ ("id", `String "1") ]);
  assert_invalid
    ~expected:[ "$.extra: is not an allowed property" ]
    object_schema
    (`Assoc [ ("id", `String "1"); ("count", `Int 2); ("extra", `Bool true) ])

let test_nested_property_paths _ =
  assert_invalid
    ~expected:[ "$.id: must be a string, not a boolean" ]
    object_schema
    (`Assoc [ ("id", `Bool true); ("count", `Int 2) ]);
  assert_invalid
    ~expected:[ "$.count: is below the minimum (-1 vs 0)" ]
    object_schema
    (`Assoc [ ("id", `String "1"); ("count", `Int (-1)) ])

let test_enum _ =
  assert_valid object_schema
    (`Assoc [ ("id", `String "1"); ("count", `Int 2); ("role", `String "owner") ]);
  assert_invalid
    ~expected:[ "$.role: is not one of the allowed values" ]
    object_schema
    (`Assoc [ ("id", `String "1"); ("count", `Int 2); ("role", `String "admin") ])

let test_array_items _ =
  assert_valid object_schema
    (`Assoc [ ("id", `String "1"); ("count", `Int 2); ("tags", `List [ `String "a" ]) ]);
  assert_invalid
    ~expected:[ "$.tags[1]: must be a string, not an integer" ]
    object_schema
    (`Assoc
       [
         ("id", `String "1"); ("count", `Int 2); ("tags", `List [ `String "a"; `Int 2 ]);
       ])

let test_any_of_nullable _ =
  let schema = nullable string_schema in
  assert_valid schema (`String "x");
  assert_valid schema `Null;
  assert_invalid
    ~expected:[ "$: must be a string or null, not an integer" ]
    schema (`Int 1)

let test_one_of_variant _ =
  assert_valid variant_schema (`List [ `String "Point"; `Int 1 ]);
  assert_valid variant_schema (`List [ `String "Origin" ]);
  (* The wrong arity matches no branch, and the wrong tag fails the const. *)
  assert_invalid variant_schema (`List [ `String "Origin"; `Int 1 ]);
  assert_invalid variant_schema (`List [ `String "Circle" ])

let test_string_and_number_bounds _ =
  let schema =
    `Assoc [ ("type", `String "string"); ("minLength", `Int 2); ("maxLength", `Int 3) ]
  in
  assert_valid schema (`String "ab");
  assert_invalid schema (`String "a");
  assert_invalid schema (`String "abcd")

(* The keywords [@check] emits beyond plain bounds. *)
let test_check_keywords _ =
  let pattern ?description p =
    `Assoc
      (("pattern", `String p)
      :: Option.to_list (Option.map (fun d -> ("description", `String d)) description))
  in
  assert_valid (pattern "^a") (`String "abc");
  assert_valid (pattern "b") (`String "abc");
  assert_invalid
    ~expected:[ "$: does not match the pattern /^b/" ]
    (pattern "^b") (`String "abc");
  assert_invalid ~expected:[ "$: must be only digits" ]
    (pattern ~description:"only digits" "^[0-9]*$")
    (`String "12a");
  (* A pattern ocaml-re cannot read never matches rather than raising. *)
  assert_invalid (pattern "a(?=b)") (`String "ab");
  let all = `Assoc [ ("allOf", `List [ pattern "^a"; pattern "c$" ]) ] in
  assert_valid all (`String "abc");
  assert_invalid ~expected:[ "$: does not match the pattern /c$/" ] all (`String "ab");
  let exclusive =
    `Assoc [ ("exclusiveMinimum", `Int 0); ("exclusiveMaximum", `Float 1.) ]
  in
  assert_valid exclusive (`Float 0.5);
  assert_invalid
    ~expected:[ "$: is not above the exclusive minimum (0 vs 0)" ]
    exclusive (`Int 0);
  assert_invalid
    ~expected:[ "$: is not below the exclusive maximum (1 vs 1)" ]
    exclusive (`Float 1.);
  let divisor = `Assoc [ ("multipleOf", `Int 3) ] in
  assert_valid divisor (`Int 9);
  assert_invalid ~expected:[ "$: is not a multiple of 3 (10)" ] divisor (`Int 10);
  assert_invalid (`Assoc [ ("multipleOf", `Int 1) ]) (`Float 1.5)

(* When the value's type admits only one [anyOf] branch, its own errors are reported. *)
let test_any_of_reports_the_only_admitted_branch _ =
  let nullable =
    `Assoc
      [
        ( "anyOf",
          `List
            [
              `Assoc [ ("type", `String "string"); ("maxLength", `Int 2) ];
              `Assoc [ ("type", `String "null") ];
            ] );
      ]
  in
  assert_invalid
    ~expected:[ "$: is longer than the maximum length (3 vs 2)" ]
    nullable (`String "abc");
  assert_invalid
    ~expected:[ "$: must be a string or null, not an integer" ]
    nullable (`Int 1)

let suite =
  "json_schema"
  >::: [
         "scalar types" >:: test_scalar_types;
         "required and additionalProperties" >:: test_required_and_additional;
         "nested property paths" >:: test_nested_property_paths;
         "enum" >:: test_enum;
         "array items" >:: test_array_items;
         "anyOf nullable" >:: test_any_of_nullable;
         "oneOf variant" >:: test_one_of_variant;
         "string and number bounds" >:: test_string_and_number_bounds;
         "check keywords" >:: test_check_keywords;
         "anyOf reports the only admitted branch"
         >:: test_any_of_reports_the_only_admitted_branch;
       ]

let () = run_test_tt_main suite

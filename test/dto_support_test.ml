open OUnit2

let test_json_field_states _ =
  assert_equal (Ok Json_field.Null) (Json_field.String.of_yojson `Null);
  assert_equal (Ok (Json_field.Value "x")) (Json_field.String.of_yojson (`String "x"));
  assert_equal (Error "expected a string or null")
    (Json_field.String.of_yojson (`Int 1));
  assert_equal None (Json_field.to_option Json_field.Absent);
  assert_equal (Some None) (Json_field.to_option Json_field.Null);
  assert_equal (Some (Some 3)) (Json_field.to_option (Json_field.Value 3));
  assert_equal (Json_field.Value 4) (Json_field.map succ (Json_field.Value 3))

let test_json_field_schema_is_nullable _ =
  assert_equal
    (`Assoc
       [
         ( "anyOf",
           `List
             [
               `Assoc [ ("type", `String "string") ];
               `Assoc [ ("type", `String "null") ];
             ] );
       ])
    Json_field.String.t_openapi_schema

let test_timestamp_round_trip _ =
  let json = Timestamp.to_yojson Ptime.epoch in
  assert_equal (`String "1970-01-01T00:00:00.000000-00:00") json;
  assert_equal (Ok Ptime.epoch) (Timestamp.of_yojson json);
  assert_equal (Error "expected an RFC 3339 timestamp")
    (Timestamp.of_yojson (`String "yesterday"));
  assert_equal
    (`Assoc [ ("format", `String "date-time"); ("type", `String "string") ])
    Timestamp.t_openapi_schema

let () =
  run_test_tt_main
    ("dto support"
    >::: [
           "json field states" >:: test_json_field_states;
           "json field schema is nullable" >:: test_json_field_schema_is_nullable;
           "timestamp round trip" >:: test_timestamp_round_trip;
         ])

open OUnit2
open Orest_web

type editable = {
  title : string; [@openapi.minLength "1"] [@openapi.maxLength "3"]
  bio : string option; [@openapi.maxLength "5"]
  count : int; [@openapi.min "0"] [@openapi.max "10"]
  tags : string list; [@openapi.maxItems "2"]
}
[@@deriving to_yojson, openapi_schema, response_codec, patch]

type request = {
  title : string; [@openapi.minLength "1"] [@openapi.maxLength "3"]
  count : int; [@openapi.min "0"] [@openapi.max "10"]
  mode : string; [@openapi.enum "a,b"]
}
[@@deriving of_yojson { strict = true }, openapi_schema, request_codec]

let test_constraints _ =
  let called = ref false in
  let codec =
    request_codec ~validate:(fun value ->
        called := true;
        Ok value)
  in
  let result =
    Api_codec.Request.validate codec { title = ""; count = 11; mode = "c" }
  in
  (match result with
  | Error errors ->
      assert_equal [ "title"; "count"; "mode" ]
        (List.map (fun (e : Validation.error) -> e.field) errors)
  | Ok _ -> assert_failure "invalid fields accepted");
  assert_bool "domain conversion must not run" (not !called);
  assert_bool "Unicode code points, not bytes"
    (Result.is_ok
       (Api_codec.Request.validate codec { title = "你好"; count = 10; mode = "a" }));
  assert_bool "valid input reaches domain conversion" !called

let test_patch _ =
  let decode text = editable_patch_of_yojson (Yojson.Safe.from_string text) in
  let absent = { title = None; bio = Json_field.Absent; count = None; tags = None } in
  assert_equal (Ok absent) (decode "{}");
  assert_equal (Ok { absent with bio = Json_field.Null }) (decode {|{"bio":null}|});
  assert_equal
    (Ok { absent with title = Some "abc"; bio = Json_field.Value "hi" })
    (decode {|{"title":"abc","bio":"hi"}|});
  assert_bool "non-nullable field cannot be cleared"
    (Result.is_error (decode {|{"title":null}|}));
  assert_bool "unknown field rejected" (Result.is_error (decode {|{"extra":1}|}));
  let codec = editable_patch_codec ~validate:Validation.valid in
  assert_bool "omission is valid"
    (Result.is_ok (Api_codec.Request.validate codec absent));
  assert_bool "nullable clearing is valid"
    (Result.is_ok
       (Api_codec.Request.validate codec { absent with bio = Json_field.Null }));
  assert_bool "provided patch fields are validated"
    (Result.is_error
       (Api_codec.Request.validate codec { absent with title = Some "long" }));
  assert_bool "list cardinality validated"
    (Result.is_error
       (Api_codec.Request.validate codec { absent with tags = Some [ "a"; "b"; "c" ] }));
  assert_bool "schema rejects null for non-nullable field"
    (Result.is_error
       (Json_schema.validate ~schema:editable_patch_openapi_schema
          (`Assoc [ ("title", `Null) ])));
  assert_equal (Ok ())
    (Json_schema.validate ~schema:editable_patch_openapi_schema
       (`Assoc [ ("bio", `Null) ]))

let () =
  run_test_tt_main
    ("derived requests"
    >::: [ "constraints" >:: test_constraints; "patch" >:: test_patch ])

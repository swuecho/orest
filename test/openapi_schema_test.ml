open OUnit2

type nested = { value : string }
[@@deriving openapi_schema] [@@openapi.component "Nested"]

module Qualified = struct
  type t = { enabled : bool }
  [@@deriving openapi_schema] [@@openapi.component "Qualified"]
end

type sample = {
  nested : nested;
  items : nested list;
  qualified : Qualified.t;
  maybe : string option; [@openapi.required]
  created : string; [@openapi.format "date-time"]
  defaulted : bool; [@default false]
}
[@@deriving openapi_schema] [@@openapi.component "Sample"]

let exercise_fields sample =
  ( sample.nested.value,
    List.map (fun nested -> nested.value) sample.items,
    sample.qualified.enabled,
    sample.maybe,
    sample.created,
    sample.defaulted )

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

let test_nested_and_qualified_types _ =
  ignore
    (exercise_fields
       {
         nested = { value = "nested" };
         items = [];
         qualified = { enabled = true };
         maybe = None;
         created = "now";
         defaulted = false;
       });
  let properties = assoc "properties" sample_openapi_schema in
  assert_equal nested_openapi_schema (assoc "nested" properties);
  assert_equal nested_openapi_schema (properties |> assoc "items" |> assoc "items");
  assert_equal Qualified.t_openapi_schema (assoc "qualified" properties)

let test_required_defaults_and_format _ =
  assert_equal
    (`List
       [
         `String "nested";
         `String "items";
         `String "qualified";
         `String "maybe";
         `String "created";
       ])
    (assoc "required" sample_openapi_schema);
  let created = sample_openapi_schema |> assoc "properties" |> assoc "created" in
  assert_equal (`String "date-time") (assoc "format" created)

let test_component_names _ =
  assert_equal (`String "Nested") (assoc "x-component-name" nested_openapi_schema);
  assert_equal (`String "Sample") (assoc "x-component-name" sample_openapi_schema)

let suite =
  "openapi-schema"
  >::: [
         "nested types" >:: test_nested_and_qualified_types;
         "required, defaults, and format" >:: test_required_defaults_and_format;
         "component names" >:: test_component_names;
       ]

let () = run_test_tt_main suite

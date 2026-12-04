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

type status = Draft | Published [@openapi.name "published"]
[@@deriving openapi_schema] [@@openapi.component "Status"]

type shape = Point of int * int | Circle of { radius : float } | Origin
[@@deriving to_yojson, openapi_schema] [@@openapi.component "Shape"]

type renamed = First [@openapi.name "one"] | Second of string [@openapi.name "two"]
[@@deriving to_yojson, openapi_schema]

let _ = [ First; Second "x" ]

type constrained = {
  name : string; [@check "1 <= string <= 10"]
  score : int; [@check "0 <= number <= 100"]
  code : string; [@check {|/^[a-z]+$/|}]
  kind : string; [@check "'a' | 'b' | 'c'"]
  note : string; [@openapi.description "A note"]
  optional_score : int option; [@check "number > 0"]
}
[@@deriving openapi_schema] [@@openapi.component "Constrained"]

type branded = {
  id : string; [@openapi.brand "WidgetId"]
  owner : string option; [@openapi.brand "UserId"]
  owners : string list; [@openapi.brand "UserId"]
}
[@@deriving openapi_schema] [@@openapi.component "Branded"]

let _ = [ Draft; Published ]

let exercise_constrained value =
  (value.name, value.score, value.code, value.kind, value.note, value.optional_score)

let exercise_branded value = (value.id, value.owner, value.owners)

let _ =
  ignore
    (exercise_constrained
       {
         name = "a";
         score = 0;
         code = "a";
         kind = "a";
         note = "a";
         optional_score = None;
       })

let exercise_fields sample =
  ( sample.nested.value,
    List.map (fun nested -> nested.value) sample.items,
    sample.qualified.enabled,
    sample.maybe,
    sample.created,
    sample.defaulted )

let _ = ignore (exercise_branded { id = "1"; owner = None; owners = [ "1" ] })

let assoc name = function
  | `Assoc fields -> List.assoc name fields
  | _ -> assert_failure (name ^ " is not an object")

let assoc_opt name = function `Assoc fields -> List.assoc_opt name fields | _ -> None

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

let test_nullary_variant_is_an_enum _ =
  assert_equal (`String "string") (assoc "type" status_openapi_schema);
  assert_equal
    (`List [ `String "Draft"; `String "published" ])
    (assoc "enum" status_openapi_schema);
  assert_equal (`String "Status") (assoc "x-component-name" status_openapi_schema)

let one_of schema =
  match assoc "oneOf" schema with
  | `List branches -> branches
  | _ -> assert_failure "expected a oneOf"

let prefix_items branch =
  match assoc "prefixItems" branch with
  | `List items -> items
  | _ -> assert_failure "expected prefixItems"

let test_payload_variant_is_a_tagged_union _ =
  (* The derived schema must describe the array encoding that [to_yojson] produces. *)
  assert_equal
    (`List [ `String "Point"; `Int 1; `Int 2 ])
    (shape_to_yojson (Point (1, 2)));
  assert_equal
    (`List [ `String "Circle"; `Assoc [ ("radius", `Float 1.5) ] ])
    (shape_to_yojson (Circle { radius = 1.5 }));
  assert_equal (`List [ `String "Origin" ]) (shape_to_yojson Origin);
  assert_equal (`String "Shape") (assoc "x-component-name" shape_openapi_schema);
  match one_of shape_openapi_schema with
  | [ point; circle; origin ] ->
      assert_equal (`Int 3) (assoc "minItems" point);
      assert_equal (`Int 3) (assoc "maxItems" point);
      assert_equal
        [
          `Assoc [ ("const", `String "Point") ];
          `Assoc [ ("type", `String "integer") ];
          `Assoc [ ("type", `String "integer") ];
        ]
        (prefix_items point);
      assert_equal
        [
          `Assoc [ ("const", `String "Circle") ];
          `Assoc
            [
              ("type", `String "object");
              ( "properties",
                `Assoc [ ("radius", `Assoc [ ("type", `String "number") ]) ] );
              ("required", `List [ `String "radius" ]);
              ("additionalProperties", `Bool false);
            ];
        ]
        (prefix_items circle);
      assert_equal (`Int 1) (assoc "minItems" origin);
      assert_equal [ `Assoc [ ("const", `String "Origin") ] ] (prefix_items origin)
  | _ -> assert_failure "expected three branches"

let test_payload_variant_honours_constructor_names _ =
  match one_of renamed_openapi_schema with
  | [ first; second ] ->
      assert_equal [ `Assoc [ ("const", `String "one") ] ] (prefix_items first);
      assert_equal
        [ `Assoc [ ("const", `String "two") ]; `Assoc [ ("type", `String "string") ] ]
        (prefix_items second)
  | _ -> assert_failure "expected two branches"

let test_field_constraints _ =
  let properties = assoc "properties" constrained_openapi_schema in
  let name = assoc "name" properties in
  assert_equal (`Int 1) (assoc "minLength" name);
  assert_equal (`Int 10) (assoc "maxLength" name);
  let score = assoc "score" properties in
  assert_equal (`Int 0) (assoc "minimum" score);
  assert_equal (`Int 100) (assoc "maximum" score);
  assert_equal
    (`List [ `Assoc [ ("pattern", `String "^[a-z]+$") ] ])
    (assoc "allOf" (assoc "code" properties));
  assert_equal
    (`List [ `String "a"; `String "b"; `String "c" ])
    (assoc "enum" (assoc "kind" properties));
  assert_equal (`String "A note") (assoc "description" (assoc "note" properties));
  (* A constraint on an [option] field lands on the concrete branch of its [anyOf]. *)
  let optional_score = assoc "optional_score" properties in
  let branch =
    match assoc "anyOf" optional_score with
    | `List (first :: _) -> first
    | _ -> assert_failure "expected an anyOf with a concrete branch"
  in
  assert_equal (`Int 0) (assoc "exclusiveMinimum" branch);
  assert_equal
    (`List
       [
         `String "name"; `String "score"; `String "code"; `String "kind"; `String "note";
       ])
    (assoc "required" constrained_openapi_schema)

let test_field_branding _ =
  let properties = assoc "properties" branded_openapi_schema in
  (* A scalar field is named and marked as a brand at the field schema. *)
  let id = assoc "id" properties in
  assert_equal (`String "WidgetId") (assoc "x-component-name" id);
  assert_equal (`Bool true) (assoc "x-brand" id);
  (* An [option] field brands the concrete branch of its [anyOf], not the union. *)
  let owner = assoc "owner" properties in
  assert_equal None (assoc_opt "x-component-name" owner);
  let owner_branch =
    match assoc "anyOf" owner with
    | `List (first :: _) -> first
    | _ -> assert_failure "expected an anyOf with a concrete branch"
  in
  assert_equal (`String "UserId") (assoc "x-component-name" owner_branch);
  assert_equal (`Bool true) (assoc "x-brand" owner_branch);
  (* A list field brands its items, so the array itself stays an array. *)
  let owners = assoc "owners" properties in
  assert_equal None (assoc_opt "x-component-name" owners);
  let items = assoc "items" owners in
  assert_equal (`String "UserId") (assoc "x-component-name" items);
  assert_equal (`Bool true) (assoc "x-brand" items)

let suite =
  "openapi-schema"
  >::: [
         "nested types" >:: test_nested_and_qualified_types;
         "required, defaults, and format" >:: test_required_defaults_and_format;
         "component names" >:: test_component_names;
         "nullary variant is an enum" >:: test_nullary_variant_is_an_enum;
         "payload variant is a tagged union" >:: test_payload_variant_is_a_tagged_union;
         "payload variant honours constructor names"
         >:: test_payload_variant_honours_constructor_names;
         "field constraints" >:: test_field_constraints;
         "field branding" >:: test_field_branding;
       ]

let () = run_test_tt_main suite

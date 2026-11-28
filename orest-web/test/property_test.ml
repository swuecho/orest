(* Properties the core codecs must hold for every input, not just the examples the other
   suites pin. A test that only asserts the current output of the current input does not
   survive a mutation; these state the invariant instead. *)

open OUnit2

let assoc name = function `Assoc fields -> List.assoc_opt name fields | _ -> None

let expect_ok = function
  | Ok value -> value
  | Error message -> assert_failure ("expected Ok, got Error " ^ message)

(* A decimal integer survives a parse for every value whose string form is its wire
   form; a non-numeric string is rejected. *)
let test_integer_round_trip _ =
  List.iter
    (fun value ->
      assert_equal (Ok value)
        (Scalar_codec.parse Scalar_codec.int (string_of_int value));
      assert_equal
        (Ok (Int32.of_int value))
        (Scalar_codec.parse Scalar_codec.int32 (Int32.to_string (Int32.of_int value)));
      assert_equal
        (Ok (Int64.of_int value))
        (Scalar_codec.parse Scalar_codec.int64 (Int64.to_string (Int64.of_int value))))
    [ -1000; -1; 0; 1; 42; 1000 ];
  assert_bool "letters are not an int"
    (Result.is_error (Scalar_codec.parse Scalar_codec.int "x"))

let test_bool _ =
  assert_equal (Ok true) (Scalar_codec.parse Scalar_codec.bool "true");
  assert_equal (Ok false) (Scalar_codec.parse Scalar_codec.bool "false");
  assert_bool "yes is not a bool"
    (Result.is_error (Scalar_codec.parse Scalar_codec.bool "yes"))

(* The enum schema is the source of the generated union, so the wire names in the schema
   must be exactly the names the parser accepts. *)
type kind = Draft | Published

let kind_name = function Draft -> "draft" | Published -> "published"
let kind = Scalar_codec.enumeration ~print:kind_name [ Draft; Published ]

let test_enumeration _ =
  let codec = kind in
  List.iter
    (fun (name, value) -> assert_equal (Ok value) (Scalar_codec.parse codec name))
    [ ("draft", Draft); ("published", Published) ];
  assert_bool "unknown case is rejected"
    (Result.is_error (Scalar_codec.parse codec "x"));
  assert_equal
    (Some (`List [ `String "draft"; `String "published" ]))
    (assoc "enum" (Scalar_codec.schema codec));
  assert_raises
    (Invalid_argument "Scalar_codec.enumeration: two values print the same name")
    (fun () -> Scalar_codec.enumeration ~print:(fun _ -> "same") [ Draft; Published ])

(* [or_else] tries the left codec first and only then the right one. *)
let test_or_else_prefers_left _ =
  let codec =
    Scalar_codec.or_else
      (Scalar_codec.enumeration ~print:(fun _ -> "a") [ 1 ])
      (Scalar_codec.enumeration ~print:(fun _ -> "b") [ 2 ])
  in
  assert_equal (Ok 1) (Scalar_codec.parse codec "a");
  assert_equal (Ok 2) (Scalar_codec.parse codec "b");
  assert_bool "neither case is rejected"
    (Result.is_error (Scalar_codec.parse codec "c"))

(* [map] changes the parsed value but not the documented wire form. *)
let test_map_preserves_schema _ =
  let mapped =
    Scalar_codec.map String.length
      (fun length -> String.make length 'x')
      Scalar_codec.string
  in
  assert_equal (Ok 3) (Scalar_codec.parse mapped "abc");
  assert_equal (Scalar_codec.schema Scalar_codec.string) (Scalar_codec.schema mapped)

(* [refine] keeps the codec's schema but can reject a parsed value. *)
let test_refine _ =
  let positive =
    Scalar_codec.refine
      (fun value -> if value > 0 then Ok value else Error "not positive")
      Fun.id Scalar_codec.int
  in
  assert_equal (Ok 5) (Scalar_codec.parse positive "5");
  assert_bool "zero is rejected" (Result.is_error (Scalar_codec.parse positive "0"));
  assert_equal (Scalar_codec.schema Scalar_codec.int) (Scalar_codec.schema positive)

(* The law every codec keeps: [print] is a right inverse of [parse], so a client that
   prints a value sends exactly what the server parses back. Each list holds values a
   parse can produce, including the edges. *)
let mapped_length =
  Scalar_codec.map String.length
    (fun length -> String.make length 'x')
    Scalar_codec.string

let round_trips name codec values =
  List.iter
    (fun value ->
      let printed = Scalar_codec.print codec value in
      assert_equal
        ~msg:(name ^ " " ^ printed)
        (Ok value)
        (Scalar_codec.parse codec printed))
    values

let time ?(ps = 0L) seconds =
  match Ptime.of_float_s seconds with
  | Some time -> (
      match Ptime.add_span time (Ptime.Span.v (0, ps)) with
      | Some time -> time
      | None -> assert_failure "time out of range")
  | None -> assert_failure "time out of range"

let date year month day =
  match Ptime.of_date (year, month, day) with
  | Some time -> time
  | None -> assert_failure "not a date"

let test_print_round_trips _ =
  round_trips "string" Scalar_codec.string [ ""; "a b"; "caf\xc3\xa9"; "/?&=#" ];
  round_trips "nonempty_string" Scalar_codec.nonempty_string [ "x"; "a b" ];
  round_trips "int" Scalar_codec.int [ min_int; -1; 0; 1; max_int ];
  round_trips "int32" Scalar_codec.int32 [ Int32.min_int; -1l; 0l; Int32.max_int ];
  round_trips "int64" Scalar_codec.int64 [ Int64.min_int; -1L; 0L; Int64.max_int ];
  round_trips "id" Scalar_codec.id [ 0L; 1L; Int64.max_int ];
  round_trips "float" Scalar_codec.float
    [ 0.; -1.5; 0.1; 1. /. 3.; 1e300; Float.min_float; Float.max_float; infinity ];
  round_trips "bool" Scalar_codec.bool [ true; false ];
  round_trips "uuid" Scalar_codec.uuid [ "123e4567-e89b-42d3-a456-426614174000" ];
  round_trips "date" Scalar_codec.date
    [ Ptime.epoch; date 2024 2 29; date 1 1 1; date 9999 12 31 ];
  round_trips "date_time" Scalar_codec.date_time
    [ Ptime.epoch; time 1.5; time ~ps:1L 0.; time 1_700_000_000.; Ptime.max ];
  round_trips "enumeration" kind [ Draft; Published ];
  round_trips "map" mapped_length [ 0; 3 ];
  round_trips "brand" (Scalar_codec.brand ~component:"WidgetId" Scalar_codec.id) [ 42L ];
  round_trips "or_else" (Scalar_codec.or_else Scalar_codec.int mapped_length) [ 0; 3 ]

(* Printing is canonical: a client sends the form the documentation shows, not whatever
   else the parser happens to accept. *)
let test_print_is_canonical _ =
  let print codec value = Scalar_codec.print codec value in
  assert_equal "true" (print Scalar_codec.bool true);
  assert_equal "0.1" (print Scalar_codec.float 0.1);
  assert_equal "2024-02-29" (print Scalar_codec.date (date 2024 2 29));
  assert_equal "1970-01-01T00:00:00Z" (print Scalar_codec.date_time Ptime.epoch);
  assert_equal "1970-01-01T00:00:01.500Z" (print Scalar_codec.date_time (time 1.5));
  assert_equal "published" (print kind Published)

(* Branding names the scalar as a component and changes nothing else. *)
let test_brand_adds_component _ =
  let branded = Scalar_codec.brand ~component:"WidgetId" Scalar_codec.string in
  assert_equal (Ok "x") (Scalar_codec.parse branded "x");
  assert_equal
    (Some (`String "WidgetId"))
    (assoc "x-component-name" (Scalar_codec.schema branded));
  assert_equal (Some (`Bool true)) (assoc "x-brand" (Scalar_codec.schema branded))

(* Every codec documents a JSON type. *)
let test_every_schema_has_a_type _ =
  List.iter
    (fun schema ->
      match assoc "type" schema with
      | Some (`String _) -> ()
      | _ -> assert_failure "a codec schema must declare a type")
    [
      Scalar_codec.schema Scalar_codec.string;
      Scalar_codec.schema Scalar_codec.int;
      Scalar_codec.schema Scalar_codec.int32;
      Scalar_codec.schema Scalar_codec.int64;
      Scalar_codec.schema Scalar_codec.bool;
      Scalar_codec.schema Scalar_codec.float;
      Scalar_codec.schema Scalar_codec.uuid;
      Scalar_codec.schema Scalar_codec.date;
      Scalar_codec.schema Scalar_codec.date_time;
    ]

(* The baseline encoding preserves every client-visible field: reading what was written
   produces a contract with no differences. (Re-encoding would digest the already-digested
   schemas, so the fixed point is on the diff, not on the text.) *)
let test_snapshot_round_trip _ =
  let schema = `Assoc [ ("type", `String "string") ] in
  let operation : Api_contract.operation =
    {
      meth = `GET;
      path = "/widgets/:id";
      tags = [ "Widgets" ];
      summary = "Get a widget";
      summary_explicit = false;
      description = None;
      operation_id = "getWidget";
      deprecated = false;
      parameters =
        [
          { name = "id"; location = `Path; required = true; description = None; schema };
        ];
      request_body = None;
      responses =
        [
          {
            status = "200";
            description = "";
            schema = Some schema;
            media_types = Api_contract.json_media_types;
            headers = [];
          };
        ];
      security = Api_contract.No_security;
    }
  in
  let operations = [ operation ] in
  let json = Api_contract_diff.Snapshot.to_yojson operations in
  let restored = expect_ok (Api_contract_diff.Snapshot.of_yojson json) in
  assert_equal []
    (Api_contract_diff.diff ~old:restored
       ~current:(Api_contract_diff.Snapshot.digest operations))

let () =
  run_test_tt_main
    ("property"
    >::: [
           "integer round trip" >:: test_integer_round_trip;
           "bool" >:: test_bool;
           "enumeration" >:: test_enumeration;
           "or_else prefers left" >:: test_or_else_prefers_left;
           "map preserves schema" >:: test_map_preserves_schema;
           "refine" >:: test_refine;
           "print round trips" >:: test_print_round_trips;
           "print is canonical" >:: test_print_is_canonical;
           "brand adds component" >:: test_brand_adds_component;
           "every schema has a type" >:: test_every_schema_has_a_type;
           "snapshot round trip" >:: test_snapshot_round_trip;
         ])

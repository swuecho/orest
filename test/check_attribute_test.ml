(* [@check "..."] end to end: each ArkType term, derived into a request codec, accepts
   what it should and names the field with the message a client sees in the 422. *)
open OUnit2
open Orest_web

type signup = {
  handle : string; [@check "3 <= string < 16 & string.alphanumeric"]
  email : string; [@check "string.email <= 254"]
  slug : string; [@check {|/^[a-z]+(-[a-z]+)*$/|}]
  plan : string; [@check "'free' | 'team'"]
  seats : int; [@check "0 < number <= 50 & number % 5"]
  ratio : float; [@check "0 < number < 1"]
  version : string option; [@check "string.semver"]
  labels : string list; [@check "string[] <= 3"]
  priority : int; [@check "1 | 2 | 3"]
}
[@@deriving request_codec]

let valid =
  {
    handle = "ada99";
    email = "ada@example.com";
    slug = "first-steps";
    plan = "team";
    seats = 5;
    ratio = 0.5;
    version = Some "1.2.3-rc.1";
    labels = [ "a"; "b" ];
    priority = 2;
  }

let errors_of codec value =
  match Api_codec.Request.validate codec value with
  | Ok _ -> []
  | Error errors -> List.map (fun (e : Validation.error) -> (e.field, e.message)) errors

let errors value = errors_of signup_codec value

let printer pairs =
  String.concat "; " (List.map (fun (field, message) -> field ^ ": " ^ message) pairs)

let test_valid _ = assert_equal ~printer [] (errors valid)

let test_each_term _ =
  let expect field message value =
    assert_equal ~printer [ (field, message) ] (errors value)
  in
  expect "handle" "is shorter than the minimum length (2 vs 3)"
    { valid with handle = "ab" };
  (* [< 16] on a length is [maxLength 15]. *)
  expect "handle" "is longer than the maximum length (16 vs 15)"
    { valid with handle = String.make 16 'a' };
  expect "handle" "must be only letters and digits" { valid with handle = "ada_99" };
  expect "email" "must be an email address" { valid with email = "ada@" };
  expect "slug" "does not match the pattern /^[a-z]+(-[a-z]+)*$/"
    { valid with slug = "First" };
  expect "plan" "is not one of the allowed values" { valid with plan = "pro" };
  expect "seats" "is not above the exclusive minimum (0 vs 0)" { valid with seats = 0 };
  expect "seats" "is not a multiple of 5 (7)" { valid with seats = 7 };
  expect "ratio" "is not below the exclusive maximum (1 vs 1)" { valid with ratio = 1. };
  expect "version" "must be a semantic version" { valid with version = Some "1.2" };
  expect "labels" "has too many items (4 > 3)"
    { valid with labels = [ "a"; "b"; "c"; "d" ] };
  expect "priority" "is not one of the allowed values" { valid with priority = 4 }

let test_option_skips_none _ =
  assert_equal ~printer [] (errors { valid with version = None })

let test_errors_accumulate _ =
  assert_equal ~printer
    [ ("email", "must be an email address"); ("seats", "is not a multiple of 5 (12)") ]
    (errors { valid with email = "x"; seats = 12 })

(* The schema a client sees: bounds, a divisor, an enum, and each pattern as an [allOf]
   part that keeps its own format and description. *)
let test_schema _ =
  let open Yojson.Safe.Util in
  let property name =
    Api_codec.Request.schema signup_codec |> member "properties" |> member name
  in
  assert_equal (`Int 3) (property "handle" |> member "minLength");
  assert_equal (`Int 15) (property "handle" |> member "maxLength");
  assert_equal
    (`List
       [
         `Assoc
           [
             ("pattern", `String "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$");
             ("format", `String "email");
             ("description", `String "an email address");
           ];
       ])
    (property "email" |> member "allOf");
  assert_equal (`Int 254) (property "email" |> member "maxLength");
  assert_equal (`Int 0) (property "seats" |> member "exclusiveMinimum");
  assert_equal (`Int 50) (property "seats" |> member "maximum");
  assert_equal (`Int 5) (property "seats" |> member "multipleOf");
  assert_equal (`List [ `Int 1; `Int 2; `Int 3 ]) (property "priority" |> member "enum")

(* Every string keyword, with values it must accept and reject. A keyword added to the
   PPX's table without a row here fails [test_keywords_have_samples]. *)
let keyword_samples =
  [
    ( "string.email",
      [ "ada@example.com"; "a.b+c@sub.example.org" ],
      [ "ada@"; "ada@example"; "a b@example.com" ] );
    ( "string.uuid",
      [ "123e4567-e89b-12d3-a456-426614174000"; "123E4567-E89B-12D3-A456-426614174000" ],
      [ "123e4567-e89b-12d3-a456-42661417400"; "123e4567e89b12d3a456426614174000" ] );
    ( "string.uuid.v1",
      [ "c232ab00-9414-11ec-b3c8-9f6bdeced846" ],
      [ "c232ab00-9414-41ec-b3c8-9f6bdeced846" ] );
    ( "string.uuid.v2",
      [ "000003e8-9414-21ec-8a00-325096b39f47" ],
      [ "000003e8-9414-11ec-8a00-325096b39f47" ] );
    ( "string.uuid.v3",
      [ "5df41881-3aed-3515-88a7-2f4a814cf09e" ],
      [ "5df41881-3aed-4515-88a7-2f4a814cf09e" ] );
    ( "string.uuid.v4",
      [ "f47ac10b-58cc-4372-a567-0e02b2c3d479" ],
      [ "f47ac10b-58cc-3372-a567-0e02b2c3d479"; "f47ac10b-58cc-4372-c567-0e02b2c3d479" ]
    );
    ( "string.uuid.v5",
      [ "2ed6657d-e927-568b-95e1-2665a8aea6a2" ],
      [ "2ed6657d-e927-468b-95e1-2665a8aea6a2" ] );
    ( "string.uuid.v6",
      [ "1ec9414c-232a-6b00-b3c8-9f6bdeced846" ],
      [ "1ec9414c-232a-7b00-b3c8-9f6bdeced846" ] );
    ( "string.uuid.v7",
      [ "017f22e2-79b0-7cc3-98c4-dc0c0c07398f" ],
      [ "017f22e2-79b0-6cc3-98c4-dc0c0c07398f" ] );
    ( "string.uuid.v8",
      [ "320c3d4d-cc00-875b-8ec9-32d5f69181c0" ],
      [ "320c3d4d-cc00-775b-8ec9-32d5f69181c0" ] );
    ( "string.url",
      [
        "https://example.com";
        "http://localhost:8080/a?b=c#d";
        "ftp://files.example.com/x";
      ],
      [ "example.com"; "https://"; "https://exa mple.com" ] );
    ( "string.ip",
      [ "192.168.0.1"; "::1"; "2001:db8::8a2e:370:7334" ],
      [ "256.0.0.1"; "1.2.3"; "2001:db8::g" ] );
    ( "string.ip.v4",
      [ "0.0.0.0"; "255.255.255.255"; "10.0.0.42" ],
      [ "256.1.1.1"; "1.2.3.4.5"; "01.2.3.4"; "1.2.3"; "::1" ] );
    ( "string.ip.v6",
      [
        "2001:0db8:85a3:0000:0000:8a2e:0370:7334";
        "2001:db8::1";
        "::";
        "::1";
        "fe80::";
        "::ffff:192.0.2.128";
        "64:ff9b::192.0.2.33";
      ],
      [
        "2001:db8:::1";
        "1:2:3:4:5:6:7:8:9";
        "12345::";
        "192.168.0.1";
        "::ffff:999.0.0.1";
      ] );
    ( "string.date",
      [
        "2024-02-29";
        "2024-02-29T13:45";
        "2024-02-29T13:45:30.123Z";
        "2024-02-29 13:45:30+05:30";
      ],
      [
        "2024-13-01";
        "2024-02-32";
        "24-02-29";
        "2024/02/29";
        "2024-02-29T24:00";
        "Feb 29 2024";
      ] );
    ( "string.date.iso",
      [ "1999-12-31"; "1999-12-31T23:59:59Z"; "1999-12-31T23:59:59-0800" ],
      [ "1999-12-31T23:60"; "1999-12-31Z"; "31-12-1999" ] );
    ( "string.date.epoch",
      [ "0"; "1700000000000"; "-86400000"; "8640000000000000"; "-8640000000000000" ],
      [ "8640000000000001"; "9000000000000000"; "1.5"; "007"; "-0" ] );
    ("string.alpha", [ ""; "abcXYZ" ], [ "abc1"; "a b"; "é" ]);
    ("string.alphanumeric", [ ""; "abc123" ], [ "abc_123"; "a-1" ]);
    ("string.digits", [ ""; "0042" ], [ "-1"; "1.0"; "x" ]);
    ("string.hex", [ "deadBEEF"; "0" ], [ ""; "0x1f"; "g" ]);
    ( "string.base64",
      [ ""; "TWFu"; "TWE="; "TQ=="; "a+/b" ],
      [ "TQ="; "TWFu!"; "TW-_"; "T" ] );
    ( "string.base64.url",
      [ ""; "TWFu"; "TW-_"; "TQ"; "TWE"; "TQ==" ],
      [ "TW+/"; "T"; "TWFu=" ] );
    ("string.integer", [ "0"; "42"; "-7" ], [ "007"; "-0"; "1.0"; "+1"; "" ]);
    ("string.numeric", [ "0"; "3"; "-0.5"; "10.25" ], [ ".5"; "1."; "01"; "1e5"; "" ]);
    ( "string.semver",
      [ "1.2.3"; "1.0.0-rc.1+build.5"; "0.0.0" ],
      [ "1.2"; "01.2.3"; "v1.2.3" ] );
    ("string.trim.preformatted", [ ""; "a"; "a b"; "a\nb" ], [ " a"; "a "; "\ta"; " " ]);
    ("string.lower.preformatted", [ ""; "abc 1-2" ], [ "Abc"; "abC" ]);
    ("string.upper.preformatted", [ ""; "ABC 1-2" ], [ "aBC"; "ABc" ]);
    ("string.capitalize.preformatted", [ ""; "Hello world"; "1st" ], [ "hello" ]);
  ]

let test_keyword_samples _ =
  List.iter
    (fun (keyword, accepts, rejects) ->
      let pattern =
        match
          List.find_opt
            (fun (name, _, _, _) -> name = keyword)
            Ppx_openapi_schema.check_string_keywords
        with
        | Some (_, _, _, pattern) -> pattern
        | None -> assert_failure ("no such keyword " ^ keyword)
      in
      let schema = `Assoc [ ("pattern", `String pattern) ] in
      let valid value = Openapi.Json_schema.validate ~schema (`String value) = Ok () in
      List.iter
        (fun value ->
          assert_bool (Printf.sprintf "%s must accept %S" keyword value) (valid value))
        accepts;
      List.iter
        (fun value ->
          assert_bool
            (Printf.sprintf "%s must reject %S" keyword value)
            (not (valid value)))
        rejects)
    keyword_samples

let test_keywords_have_samples _ =
  List.iter
    (fun (name, _, _, pattern) ->
      assert_bool (name ^ " has no samples")
        (List.exists (fun (k, _, _) -> k = name) keyword_samples);
      (* The PPX's own check, so a keyword can never fail only at runtime. *)
      ignore (Re.Perl.re pattern))
    Ppx_openapi_schema.check_string_keywords

(* [number.epoch] is ArkType's Date range in milliseconds, an integer on a [float]. *)
type event = { at : float [@check "number.epoch"] } [@@deriving request_codec]

let test_number_epoch _ =
  let errors at = errors_of event_codec { at } in
  assert_equal ~printer [] (errors 1.7e12);
  assert_equal ~printer
    [ ("at", "is above the maximum (8.64e+15 vs 8.64e+15)") ]
    (errors 8.640000000000001e15);
  assert_equal ~printer [ ("at", "is not a multiple of 1 (1.5)") ] (errors 1.5)

let () =
  run_test_tt_main
    ("check_attribute"
    >::: [
           "valid input passes" >:: test_valid;
           "each term rejects what it should" >:: test_each_term;
           "an option checks only a present value" >:: test_option_skips_none;
           "errors accumulate across fields" >:: test_errors_accumulate;
           "the schema carries every rule" >:: test_schema;
           "each keyword accepts and rejects its samples" >:: test_keyword_samples;
           "every keyword has samples and compiles" >:: test_keywords_have_samples;
           "number.epoch" >:: test_number_epoch;
         ])

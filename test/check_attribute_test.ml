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

let errors value =
  match Api_codec.Request.validate signup_codec value with
  | Ok _ -> []
  | Error errors -> List.map (fun (e : Validation.error) -> (e.field, e.message)) errors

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

let () =
  run_test_tt_main
    ("check_attribute"
    >::: [
           "valid input passes" >:: test_valid;
           "each term rejects what it should" >:: test_each_term;
           "an option checks only a present value" >:: test_option_skips_none;
           "errors accumulate across fields" >:: test_errors_accumulate;
           "the schema carries every rule" >:: test_schema;
         ])

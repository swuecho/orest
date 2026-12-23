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

(* [@check] on one field: [n : typ] with the given ArkType definition. *)
let check_field typ definition =
  let source = Printf.sprintf "type t = { n : %s [@check {|%s|}] }" typ definition in
  match Ppxlib.Parse.implementation (Lexing.from_string source) with
  | [
   {
     pstr_desc =
       Ppxlib.Pstr_type (_, [ { ptype_kind = Ppxlib.Ptype_record [ field ]; _ } ]);
     _;
   };
  ] -> (
      try Ok (Ppx_openapi_schema.field_constraints field)
      with Ppxlib.Location.Error error -> Error (Ppxlib.Location.Error.message error))
  | _ -> assert_failure "invalid test declaration"

let contains ~sub text =
  let n = String.length sub in
  let rec go i =
    i + n <= String.length text && (String.sub text i n = sub || go (i + 1))
  in
  go 0

(* Each definition is a located PPX error whose message says what to write instead. *)
let test_check_errors _ =
  List.iter
    (fun (typ, definition, expected) ->
      match check_field typ definition with
      | Ok _ -> assert_failure (Printf.sprintf "%s on %s was accepted" definition typ)
      | Error message ->
          assert_bool
            (Printf.sprintf "%s on %s: %S lacks %S" definition typ message expected)
            (contains ~sub:expected message))
    [
      ("int", "string >= 1", "this field is int, so its subject is number, not string");
      ("string list", "number[] <= 1", "its subject is string[], not number[]");
      ("bool", "boolean", "narrows a string, int, float, list, or array field");
      ("string", "string", "string alone adds no constraint");
      ("string", "string >= -1", "a length limit is a non-negative integer");
      ("string list", "string[] <= 1.5", "an item count limit is a non-negative integer");
      ("int", "10 <= number <= 2", "the intersection of >= 10 and <= 2 is unsatisfiable");
      ("int", "number > 3 & number < 4", "unsatisfiable for an int");
      ("float", "number > 1 & number < 1", "unsatisfiable");
      ("string", "string > 3 & string < 4", "unsatisfiable");
      ("int", "5 < number", "a left bound needs a right bound; write number > 5");
      ("int", "10 > number > 2", "a range is written with < or <= on both sides");
      ("int", "number == 3", "a number is a literal: write 3");
      ("int", "number % 0", "a divisor is a positive integer");
      ("string", "string % 2", "% divides a number");
      ("string", "/a(?=b)/", "is not a supported regex");
      ("string", "/abc/i", "regex flags are not supported");
      ("string", "/abc", "unterminated regex");
      ("string", "'abc", "unterminated string literal");
      ("int", "'a' | 'b'", "a literal must be a value of the field's type (number)");
      ("int", "1.5 | 2", "1.5 is not an int literal");
      ("string", "'a' | string >= 1", "literals combine only with other literals");
      ("string", "'a' & 'b'", "literals combine only with other literals");
      ("string", "string >= 1 | string.email", "a union of constraints is not supported");
      ("string", "string.trim", "string.trim is an ArkType morph");
      ( "string",
        "string.lower",
        "To require input that is already in that form, use string.lower.preformatted"
      );
      ("string", "string.date.parse", "Use [@validate] or [@parse] for a conversion");
      ("string", "string.numeric.parse", "is an ArkType morph");
      ( "string",
        "string.creditCard",
        "unknown keyword string.creditCard; [@check] knows string.email" );
      ("string list", "string.email[]", "constraints on array items are not supported");
      ("string", "string >= 1 &", "expected a constraint");
      ("string", "string >= 1 string", "unexpected string");
      ("string", "string ! 1", "unexpected character '!'");
    ]

(* Each definition lowers to exactly these JSON Schema keywords. *)
let test_check_keywords _ =
  let email =
    `Assoc
      [
        ("pattern", `String {|^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$|});
        ("format", `String "email");
        ("description", `String "an email address");
      ]
  in
  List.iter
    (fun (typ, definition, expected) ->
      match check_field typ definition with
      | Ok actual ->
          assert_equal ~msg:definition
            ~printer:(fun c -> Yojson.Safe.to_string (`Assoc c))
            expected actual
      | Error message -> assert_failure (definition ^ ": " ^ message))
    [
      ("string", "1 <= string <= 20", [ ("minLength", `Int 1); ("maxLength", `Int 20) ]);
      (* A strict bound on a length is the inclusive one next to it. *)
      ("string", "0 < string < 9", [ ("minLength", `Int 1); ("maxLength", `Int 8) ]);
      ("string", "string == 8", [ ("minLength", `Int 8); ("maxLength", `Int 8) ]);
      (* On a number a strict bound stays exclusive, as ArkType's JSON Schema has it. *)
      ( "int option",
        "0 < number <= 10",
        [ ("exclusiveMinimum", `Int 0); ("maximum", `Int 10) ] );
      ("int", "number >= -5", [ ("minimum", `Int (-5)) ]);
      ( "float",
        "0.5 <= number < 1",
        [ ("minimum", `Float 0.5); ("exclusiveMaximum", `Int 1) ] );
      (* An intersection keeps the tighter bound; a strict one wins a tie. *)
      ("int", "number > 1 & number >= 3", [ ("minimum", `Int 3) ]);
      ("int", "number >= 3 & number > 3", [ ("exclusiveMinimum", `Int 3) ]);
      ("int", "number <= 9 & number < 20", [ ("maximum", `Int 9) ]);
      (* Divisors combine to their least common multiple. *)
      ("int", "number % 4 & number % 6", [ ("multipleOf", `Int 12) ]);
      ("float", "number.integer", [ ("multipleOf", `Int 1) ]);
      ("int", "number.integer", []);
      ( "int64",
        "number.safe",
        [ ("minimum", `Int (-9007199254740991)); ("maximum", `Int 9007199254740991) ] );
      ("string array", "string[] >= 1", [ ("minItems", `Int 1) ]);
      ("Item.t list", "unknown[] < 5", [ ("maxItems", `Int 4) ]);
      ( "string",
        "'a' | \"b\" | 'c d'",
        [ ("enum", `List [ `String "a"; `String "b"; `String "c d" ]) ] );
      ("int", "1 | 2 | 3", [ ("enum", `List [ `Int 1; `Int 2; `Int 3 ]) ]);
      ("float", "0.5 | 1", [ ("enum", `List [ `Float 0.5; `Float 1. ]) ]);
      ("string", "string.email", [ ("allOf", `List [ email ]) ]);
      ( "string",
        "string.email <= 254",
        [ ("maxLength", `Int 254); ("allOf", `List [ email ]) ] );
      ( "string",
        {|/^[a-z]+$/ & /\/x/|},
        [
          ( "allOf",
            `List
              [
                `Assoc [ ("pattern", `String "^[a-z]+$") ];
                `Assoc [ ("pattern", `String {|\/x|}) ];
              ] );
        ] );
      ("string option", "string >= 1", [ ("minLength", `Int 1) ]);
    ]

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

(* A dropped attribute is a dropped rule, so one that no deriver on the type reads is a
   PPX error that names what to write. *)
let test_unknown_attributes _ =
  let error source =
    let structure = Ppxlib.Parse.implementation (Lexing.from_string source) in
    match Ppx_openapi_schema.rename_all_structure structure with
    | (_ : Ppxlib.structure) -> None
    | exception Ppxlib.Location.Error error ->
        Some (Ppxlib.Location.Error.message error)
  in
  List.iter
    (fun (source, expected) ->
      match error source with
      | None -> assert_failure (source ^ " was accepted")
      | Some message ->
          assert_bool
            (Printf.sprintf "%s: %S lacks %S" source message expected)
            (contains ~sub:expected message))
    [
      ( {|type t = { n : string [@chekc "string >= 1"] } [@@deriving request_codec]|},
        "unknown attribute [@chekc]; did you mean [@check]?" );
      ( "type t = { n : string [@valdate f] } [@@deriving request_codec]",
        "did you mean [@validate]?" );
      ( "type t = { n : int [@defualt 1] } [@@deriving request_decoder]",
        "did you mean [@default]?" );
      ( {|type t = { n : string [@description "x"] } [@@deriving response_codec]|},
        "did you mean [@openapi.description]?" );
      ( {|type t = { n : string } [@@deriving response_codec] [@@openapi.componnet "N"]|},
        "did you mean [@@openapi.component]?" );
      ( {|type t = A [@openapi.nmae "a"] [@@deriving openapi_schema]|},
        "did you mean [@openapi.name]?" );
      (* A near miss is an error even beside another ppx's deriver. *)
      ( {|type t = { n : string [@chekc "string >= 1"] } [@@deriving show, request_codec]|},
        "did you mean [@check]?" );
      (* Spelled correctly, on a type whose deriver does not read it. *)
      ( {|type t = { n : string [@check "string >= 1"] } [@@deriving request_decoder]|},
        "[@check] has no effect here: request_decoder does not read it" );
      ( "type t = { n : string [@validate f] } [@@deriving response_codec]",
        "[@validate] has no effect here: response_codec does not read it" );
      ( "type t = { n : int [@openapi.min 1] } [@@deriving show, request_codec]",
        "[@openapi.min] has no effect here" );
    ];
  List.iter
    (fun source ->
      Option.iter
        (fun message -> assert_failure (source ^ ": " ^ message))
        (error source))
    [
      (* Not this ppx's types. *)
      "type t = { n : string [@chekc f] } [@@deriving show]";
      "type t = { n : string [@chekc f] }";
      (* Another deriver's attribute, a namespaced one, and the compiler's. *)
      "type t = { n : string [@printer f] } [@@deriving show, request_codec]";
      {|type t = { n : string [@yojson.key "m"] } [@@deriving request_codec]|};
      {|type t = { n : string [@deprecated "old"] } [@@deriving request_codec] [@@unboxed]|};
      (* An attribute read by either of two derivers. *)
      {|type t = { n : string [@validate f] } [@@deriving response_codec, request_codec]|};
    ]

let suite =
  "openapi-schema-errors"
  >::: [
         "parameterized type" >:: test_parameterized_type;
         "tuple type" >:: test_tuple_type;
         "[@check] errors say what to write" >:: test_check_errors;
         "[@check] lowers to JSON Schema" >:: test_check_keywords;
         "request decoder errors" >:: test_request_decoder;
         "parsed field errors" >:: test_parsed_fields;
         "rename_all errors" >:: test_rename_all_errors;
         "unknown attributes" >:: test_unknown_attributes;
       ]

let () = run_test_tt_main suite

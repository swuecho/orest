open OUnit2

(* Hygienic PPX expansion: every deriver compiles without [open Orest_web]. *)
module Hygienic_without_open = struct
  let parse_nonempty value =
    if String.trim value <> "" then Ok (String.trim value) else Error "can't be blank"

  type item = { item_name : string; item_note : string option }
  [@@deriving yojson, openapi_schema, response_codec, patch]
  [@@openapi.rename_all "camelCase"]

  type create_item = {
    display_name : string; [@parse parse_nonempty]
    optional_note : string option; [@parse parse_nonempty] [@default None]
  }
  [@@deriving request_codec] [@@openapi.rename_all "camelCase"]

  type query_filter = { page_size : int [@default 20] }
  [@@deriving request_decoder] [@@openapi.rename_all "camelCase"]
end

open Orest_web

type editable = {
  title : string; [@openapi.minLength "1"] [@openapi.maxLength "3"]
  bio : string option; [@openapi.maxLength "5"]
  count : int; [@openapi.min "0"] [@openapi.max "10"]
  tags : string list; [@openapi.maxItems "2"]
}
[@@deriving yojson, openapi_schema, response_codec, patch]

type request = {
  title : string; [@openapi.minLength "1"] [@openapi.maxLength "3"]
  count : int; [@openapi.min "0"] [@openapi.max "10"]
  mode : string; [@openapi.enum "a,b"]
}
[@@deriving to_yojson, of_yojson { strict = true }, openapi_schema, request_codec]

let test_constraints _ =
  let called = ref false in
  let codec =
    request_codec
    |> Api_codec.Request.and_then (fun value ->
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
  let codec = editable_patch_codec in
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

(* Every derived codec works in both directions: what a client encodes, a server
   decodes back to the same value, and an absent patch field stays absent. *)
let test_round_trips _ =
  let request_codec = request_codec in
  let request = { title = "ab"; count = 3; mode = "a" } in
  (match Api_codec.Request.encode request_codec request with
  | Some json -> assert_equal (Ok request) (Api_codec.Request.decode request_codec json)
  | None -> assert_failure "a required body is always sent");
  let patch_codec = editable_patch_codec in
  let absent = { title = None; bio = Json_field.Absent; count = None; tags = None } in
  List.iter
    (fun patch ->
      match Api_codec.Request.encode patch_codec patch with
      | Some json -> assert_equal (Ok patch) (Api_codec.Request.decode patch_codec json)
      | None -> assert_failure "a required body is always sent")
    [
      absent;
      { absent with bio = Json_field.Null };
      {
        title = Some "abc";
        bio = Json_field.Value "hi";
        count = Some 0;
        tags = Some [];
      };
    ];
  assert_equal
    (Some (Api_codec.Request.Json (`Assoc [])))
    (Api_codec.Request.encode patch_codec absent);
  assert_equal None
    (Api_codec.Request.encode (Api_codec.Request.optional request_codec) None);
  assert_equal None (Api_codec.Request.encode Api_codec.Request.no_body ());
  let value : editable = { title = "t"; bio = None; count = 1; tags = [ "x" ] } in
  assert_equal (Ok value)
    (Api_codec.Response.decode editable_response
       (Api_codec.Response.encode editable_response value));
  let listed = Api_codec.Response.(wrap ~key:"items" (list editable_response)) in
  assert_equal
    (Ok [ value; value ])
    (Api_codec.Response.decode listed
       (Api_codec.Response.encode listed [ value; value ]))

(* [request_decoder] reads one input per field and attaches each to its own field's
   getter, so encoding and decoding agree by construction. *)
type color = Red | Blue

let color_codec =
  Scalar_codec.enumeration
    ~print:(function Red -> "red" | Blue -> "blue")
    [ Red; Blue ]

type page = { size : int; [@default 20] skip : int [@default 0] }
[@@deriving request_decoder]

type search = {
  owner : string option; [@openapi.description "Owner name"]
  label : string option;
  query : string option; [@key "q"]
  limit : int; [@default 20]
  color : color; [@codec color_codec]
  tags : string list; [@key "tag"]
  tenant : string; [@header "X-Tenant"]
  page : page; [@decoder page_decoder]
}
[@@deriving request_decoder]

let test_query_parameters _ =
  assert_equal ~printer:(String.concat ", ")
    [
      "owner query optional Owner name";
      "label query optional";
      "q query optional";
      "limit query optional";
      "color query required";
      "tag query optional";
      "X-Tenant header required";
      "size query optional";
      "skip query optional";
    ]
    (List.map
       (fun (parameter : Api_contract.parameter) ->
         String.concat " "
           ([
              parameter.name;
              (match parameter.location with
              | `Query -> "query"
              | `Header -> "header"
              | `Path -> "path");
              (if parameter.required then "required" else "optional");
            ]
           @ Option.to_list parameter.description))
       (Request_decoder.parameters search_decoder))

let test_query_decoding _ =
  let decode ?(headers = [ ("X-Tenant", "acme") ]) query =
    Request_decoder.decode search_decoder (Http.request ~query ~headers ())
  in
  assert_equal
    (Ok
       {
         owner = Some "ada";
         label = None;
         query = Some "draft";
         limit = 20;
         color = Blue;
         tags = [ "a"; "b" ];
         tenant = "acme";
         page = { size = 5; skip = 0 };
       })
    (decode
       [
         ("owner", "ada");
         ("q", "draft");
         ("color", "blue");
         ("tag", "a");
         ("tag", "b");
         ("size", "5");
       ]);
  assert_bool "a missing required query parameter is rejected"
    (Result.is_error (decode []));
  assert_bool "a missing required header is rejected"
    (Result.is_error (decode ~headers:[] [ ("color", "red") ]));
  assert_bool "a value its codec cannot parse is rejected"
    (Result.is_error (decode [ ("color", "green") ]))

(* Two fields share a type, so only a round trip can tell their getters apart; the
   derived decoder cannot attach one to the wrong field. *)
let test_query_round_trip _ =
  let round_trip value =
    let inputs = Request_decoder.encode search_decoder value in
    let at location =
      List.filter_map
        (fun (where, name, value) ->
          if where = location then Some (name, value) else None)
        inputs
    in
    Request_decoder.decode search_decoder
      (Http.request ~query:(at `Query) ~headers:(at `Header) ())
  in
  List.iter
    (fun value -> assert_equal (Ok value) (round_trip value))
    [
      {
        owner = None;
        label = None;
        query = None;
        limit = 20;
        color = Red;
        tags = [];
        tenant = "t";
        page = { size = 20; skip = 0 };
      };
      {
        owner = Some "ada";
        label = Some "a b&c=d";
        query = Some "";
        limit = 1;
        color = Blue;
        tags = [ "x"; "y" ];
        tenant = "acme";
        page = { size = 3; skip = 9 };
      };
    ]

(* A request record with [@parse] and [@validate] fields is what the handler receives;
   its string-typed wire record is generated, and the conversion runs as validation. *)
type slug = Slug of string

let parse_slug value =
  if value <> "" && String.for_all (fun c -> c >= 'a' && c <= 'z') value then
    Ok (Slug value)
  else Error "must be lowercase letters"

let blank_checked ~field value =
  Validation.string ~field [ (Validation.nonempty, "can't be blank") ] value

type create = {
  slug : slug; [@parse parse_slug] [@key "handle"]
  title : string; [@validate blank_checked]
  note : string option; [@validate blank_checked] [@default None]
  aliases : slug list; [@parse parse_slug] [@default []]
  count : int; [@openapi.min "0"]
}
[@@deriving request_codec] [@@openapi.component "CreateThing"]

let create_codec_checked ?(validate = Validation.valid) () =
  Api_codec.Request.and_then validate create_codec

let decode_and_validate ?validate json =
  let codec = create_codec_checked ?validate () in
  match
    Api_codec.Request.decode codec
      (Api_codec.Request.Json (Yojson.Safe.from_string json))
  with
  | Error message -> `Malformed message
  | Ok wire -> (
      match Api_codec.Request.validate codec wire with
      | Ok value -> `Valid value
      | Error errors ->
          `Invalid (List.map (fun (error : Validation.error) -> error.field) errors))

let test_parsed_fields _ =
  (match
     decode_and_validate
       {|{"handle":"abc","title":"  Hello ","note":"n","aliases":["x","y"],"count":1}|}
   with
  | `Valid value ->
      assert_equal (Slug "abc") value.slug;
      assert_equal "Hello" value.title ~msg:"a field rule may normalize";
      assert_equal (Some "n") value.note;
      assert_equal [ Slug "x"; Slug "y" ] value.aliases;
      assert_equal 1 value.count ~msg:"an unconverted field is copied"
  | _ -> assert_failure "a valid body was rejected");
  (match decode_and_validate {|{"handle":"abc","title":"t","count":0}|} with
  | `Valid value ->
      assert_equal None value.note;
      assert_equal [] value.aliases
  | _ -> assert_failure "defaults were not applied");
  assert_equal
    (`Invalid [ "handle"; "title"; "aliases[1]" ])
    (decode_and_validate {|{"handle":"Bad","title":" ","aliases":["ok","X"],"count":0}|})
    ~msg:"independent field errors accumulate, named by wire key";
  assert_equal (`Invalid [ "note" ])
    (decode_and_validate {|{"handle":"a","title":"t","note":"","count":0}|});
  assert_equal (`Invalid [ "count" ])
    (decode_and_validate {|{"handle":"Bad","title":"t","count":-1}|})
    ~msg:"declared constraints are checked before conversion";
  (match decode_and_validate {|{"handle":"a","title":5,"count":0}|} with
  | `Malformed _ -> ()
  | _ -> assert_failure "a wrong JSON type is a structural error");
  (match decode_and_validate {|{"handle":"a","title":"t","count":0,"extra":1}|} with
  | `Malformed _ -> ()
  | _ -> assert_failure "the wire record is strict");
  let seen = ref None in
  ignore
    (decode_and_validate
       ~validate:(fun value ->
         seen := Some value.slug;
         Ok value)
       {|{"handle":"abc","title":"t","count":0}|});
  assert_equal (Some (Slug "abc")) !seen ~msg:"and_then receives the converted record"

let test_parsed_wire _ =
  let schema = create_wire_openapi_schema in
  let member keys json =
    List.fold_left (fun json key -> Yojson.Safe.Util.member key json) json keys
  in
  assert_equal (`String "string") (member [ "properties"; "handle"; "type" ] schema);
  assert_equal (`String "CreateThing") (member [ "x-component-name" ] schema);
  assert_equal (Ok ())
    (Json_schema.validate ~schema
       (Yojson.Safe.from_string {|{"handle":"Bad","title":"","count":0}|}))
    ~msg:"the schema documents strings, so parsing stays a validation error";
  let codec = create_codec in
  let wire : create_wire =
    { slug = "abc"; title = "t"; note = Some "n"; aliases = [ "x" ]; count = 2 }
  in
  match Api_codec.Request.encode codec wire with
  | Some payload -> assert_equal (Ok wire) (Api_codec.Request.decode codec payload)
  | None -> assert_failure "a required body is always sent"

(* [@@openapi.rename_all "camelCase"] and [@parse]/[@validate] on [@@deriving patch]. *)
type camel_dto = {
  first_name : string;
  created_at : string option;
  explicit_key : string; [@key "customName"]
}
[@@deriving yojson, openapi_schema, response_codec] [@@openapi.rename_all "camelCase"]

type validated_editable = {
  display_slug : slug; [@parse parse_slug]
  display_title : string; [@validate blank_checked]
  optional_bio : string option; [@validate blank_checked]
  alt_slug : slug option; [@parse parse_slug]
  tag_slugs : slug list; [@parse parse_slug]
  view_count : int; [@openapi.min "0"]
}
[@@deriving patch]
[@@patch.component "ValidatedEditablePatch"]
[@@openapi.rename_all "camelCase"]

let test_rename_all_and_hygiene _ =
  let value : camel_dto =
    { first_name = "Ada"; created_at = Some "2026-01-01"; explicit_key = "k" }
  in
  let json = camel_dto_to_yojson value in
  assert_equal
    (`Assoc
       [
         ("firstName", `String "Ada");
         ("createdAt", `String "2026-01-01");
         ("customName", `String "k");
       ])
    json;
  assert_equal (Ok value) (camel_dto_of_yojson json);
  assert_equal (Ok ()) (Json_schema.validate ~schema:camel_dto_openapi_schema json);
  (* Hygienic module compiled without [open Orest_web] and respects camelCase. *)
  let query_params =
    Request_decoder.parameters Hygienic_without_open.query_filter_decoder
  in
  assert_equal [ "pageSize" ]
    (List.map (fun (p : Api_contract.parameter) -> p.name) query_params);
  let hygienic_json =
    Api_codec.Response.encode Hygienic_without_open.item_response
      { item_name = "a"; item_note = None }
  in
  assert_equal (`Assoc [ ("itemName", `String "a"); ("itemNote", `Null) ]) hygienic_json;
  match
    Api_codec.Request.decode Hygienic_without_open.create_item_codec
      (Api_codec.Request.Json
         (`Assoc [ ("displayName", `String "  Ada "); ("optionalNote", `String "hi") ]))
  with
  | Ok wire -> (
      match Api_codec.Request.validate Hygienic_without_open.create_item_codec wire with
      | Ok item ->
          assert_equal "Ada" item.display_name;
          assert_equal (Some "hi") item.optional_note
      | Error _ -> assert_failure "valid hygienic create_item rejected")
  | Error message -> assert_failure message

let test_validated_patch _ =
  let decode_and_validate json =
    let codec = validated_editable_patch_codec in
    match
      Api_codec.Request.decode codec
        (Api_codec.Request.Json (Yojson.Safe.from_string json))
    with
    | Error message -> `Malformed message
    | Ok wire -> (
        match Api_codec.Request.validate codec wire with
        | Ok patch -> `Valid patch
        | Error errors ->
            `Invalid (List.map (fun (e : Validation.error) -> e.field) errors))
  in
  let current : validated_editable =
    {
      display_slug = Slug "old";
      display_title = "Old";
      optional_bio = Some "Existing bio";
      alt_slug = Some (Slug "alt");
      tag_slugs = [ Slug "one" ];
      view_count = 5;
    }
  in
  (* Empty patch leaves everything unchanged. *)
  (match decode_and_validate "{}" with
  | `Valid patch -> assert_equal current (validated_editable_apply_patch current patch)
  | _ -> assert_failure "empty patch should be valid");
  (* Validated/parsed updates and null-clearing on nullable fields. *)
  (match
     decode_and_validate
       {|{"displaySlug":"fresh","displayTitle":"  New ","optionalBio":null,"altSlug":"beta","tagSlugs":["x","y"],"viewCount":10}|}
   with
  | `Valid patch ->
      let updated = validated_editable_apply_patch current patch in
      assert_equal (Slug "fresh") updated.display_slug;
      assert_equal "New" updated.display_title;
      assert_equal None updated.optional_bio;
      assert_equal (Some (Slug "beta")) updated.alt_slug;
      assert_equal [ Slug "x"; Slug "y" ] updated.tag_slugs;
      assert_equal 10 updated.view_count
  | _ -> assert_failure "valid patch was rejected");
  (* Explicit null on a non-nullable field is a structural 400 error. *)
  (match decode_and_validate {|{"displaySlug":null}|} with
  | `Malformed _ -> ()
  | _ -> assert_failure "non-nullable parsed patch field cannot be null");
  (* Independent field errors accumulate with their camelCase wire names. *)
  assert_equal
    (`Invalid [ "displaySlug"; "displayTitle"; "optionalBio"; "altSlug"; "tagSlugs[1]" ])
    (decode_and_validate
       {|{"displaySlug":"BAD","displayTitle":" ","optionalBio":" ","altSlug":"NO","tagSlugs":["ok","NO"]}|});
  (* Component name and schema constraints are preserved on the wire schema. *)
  let schema = Api_codec.Request.schema validated_editable_patch_codec in
  assert_equal (`String "ValidatedEditablePatch")
    (Yojson.Safe.Util.member "x-component-name" schema);
  assert_equal (`Invalid [ "viewCount" ]) (decode_and_validate {|{"viewCount":-1}|})

let () =
  run_test_tt_main
    ("derived requests"
    >::: [
           "constraints" >:: test_constraints;
           "patch" >:: test_patch;
           "round trips" >:: test_round_trips;
           "query parameters" >:: test_query_parameters;
           "query decoding" >:: test_query_decoding;
           "query round trip" >:: test_query_round_trip;
           "parsed fields" >:: test_parsed_fields;
           "parsed wire" >:: test_parsed_wire;
           "rename_all and hygiene" >:: test_rename_all_and_hygiene;
           "validated patch" >:: test_validated_patch;
         ])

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
  title : string; [@check "1 <= string <= 3"]
  bio : string option; [@check "string <= 5"]
  count : int; [@check "0 <= number <= 10"]
  tags : string list; [@check "string[] <= 2"]
}
[@@deriving yojson, openapi_schema, response_codec, patch]

type request = {
  title : string; [@check "1 <= string <= 3"]
  count : int; [@check "0 <= number <= 10"]
  mode : string; [@check "'a' | 'b'"]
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
  count : int; [@check "number >= 0"]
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
  view_count : int; [@check "number >= 0"]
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

(* Self-contained [request_codec] and [response_codec], [type t] naming, [@wire M]
   enum/value codecs, and non-string [@validate]. *)
module Role = struct
  type t = Owner | Member

  let of_string = function
    | "owner" -> Ok Owner
    | "member" -> Ok Member
    | other -> Error ("unknown role: " ^ other)

  let of_yojson = function `String s -> of_string s | _ -> Error "expected a string"

  let t_openapi_schema =
    `Assoc
      [
        ("type", `String "string"); ("enum", `List [ `String "owner"; `String "member" ]);
      ]
end

module Self_contained_t = struct
  type t = { display_name : string; count : int }
  [@@deriving response_codec] [@@openapi.rename_all "camelCase"]
end

let positive_int ~field value =
  if value >= 1 then Validation.valid value else Validation.invalid field "must be >= 1"

type wire_and_int_request = {
  role : Role.t; [@wire Role]
  backup_role : Role.t option; [@wire Role] [@default None]
  version : int; [@validate positive_int]
}
[@@deriving request_codec] [@@openapi.rename_all "camelCase"]

type plain_self_contained = { label : string } [@@deriving request_codec]

let test_self_contained_wire_and_non_string_validate _ =
  (* [type t] exposes [openapi_schema] and [response_codec]. *)
  let encoded =
    Api_codec.Response.encode Self_contained_t.response_codec
      { display_name = "Ada"; count = 3 }
  in
  assert_equal (`Assoc [ ("displayName", `String "Ada"); ("count", `Int 3) ]) encoded;
  assert_equal
    (Ok ({ display_name = "Ada"; count = 3 } : Self_contained_t.t))
    (Api_codec.Response.decode Self_contained_t.response_codec encoded);
  assert_equal (Ok ())
    (Json_schema.validate ~schema:Self_contained_t.openapi_schema encoded);
  (* Self-contained plain request_codec is strict. *)
  assert_bool "strict decode"
    (Result.is_error
       (Api_codec.Request.decode plain_self_contained_codec
          (Api_codec.Request.Json (`Assoc [ ("label", `String "x"); ("extra", `Int 1) ]))));
  (* [@wire Role] derives the enum schema and validates as accumulating 422. *)
  let schema = Api_codec.Request.schema wire_and_int_request_codec in
  let role_enum =
    Yojson.Safe.Util.(schema |> member "properties" |> member "role" |> member "enum")
  in
  assert_equal (`List [ `String "owner"; `String "member" ]) role_enum;
  let run json =
    match
      Api_codec.Request.decode wire_and_int_request_codec
        (Api_codec.Request.Json (Yojson.Safe.from_string json))
    with
    | Error msg -> `Malformed msg
    | Ok wire -> (
        match Api_codec.Request.validate wire_and_int_request_codec wire with
        | Ok v -> `Valid v
        | Error errors ->
            `Invalid (List.map (fun (e : Validation.error) -> e.field) errors))
  in
  (match run {|{"role":"owner","backupRole":"member","version":2}|} with
  | `Valid (v : wire_and_int_request) ->
      assert_equal Role.Owner v.role;
      assert_equal (Some Role.Member) v.backup_role;
      assert_equal 2 v.version
  | _ -> assert_failure "expected valid wire_and_int_request");
  assert_equal
    (`Invalid [ "role"; "backupRole"; "version" ])
    (run {|{"role":"bad","backupRole":"nope","version":0}|});
  match run {|{"role":123,"version":1}|} with
  | `Malformed _ -> ()
  | _ -> assert_failure "non-string wire value should be 400 malformed"

type contact_form = {
  body : string; [@key "message[body]"] [@codec Scalar_codec.nonempty_string]
  priority : int; [@default 1]
  tags : string list; [@key "tag"]
  attachment : Form_data.file option;
      [@key "message[attachment]"]
      [@openapi.contentMediaType "application/octet-stream"]
}
[@@deriving form_codec] [@@openapi.component "ContactForm"]

let test_derived_form_codec _ =
  let sample =
    {
      body = "Hello";
      priority = 2;
      tags = [ "a"; "b" ];
      attachment =
        Some
          {
            Form_data.name = "message[attachment]";
            filename = "note.txt";
            content_type = "text/plain";
            data = "hi";
          };
    }
  in
  (* Round-trip encode -> decode. *)
  let encoded = Form_decoder.encode contact_form_form_decoder sample in
  assert_equal (Ok sample) (Form_decoder.decode contact_form_form_decoder encoded);
  (* Missing/invalid fields accumulate as 422 validation errors, not 400. *)
  (match
     Api_codec.Request.decode_and_validate contact_form_form_codec
       (Api_codec.Request.Form
          { Form_data.fields = [ ("priority", "not-an-int") ]; files = [] })
   with
  | Error (`Invalid errors) ->
      assert_equal
        [ "message[body]"; "priority" ]
        (List.map (fun (e : Validation.error) -> e.field) errors)
  | _ -> assert_failure "expected accumulating 422 validation errors");
  (* Schema carries required list, component name, and contentMediaType. *)
  let schema = Api_codec.Request.schema contact_form_form_codec in
  assert_equal (`String "ContactForm")
    (Yojson.Safe.Util.member "x-component-name" schema);
  assert_equal
    (`List [ `String "message[body]" ])
    (Yojson.Safe.Util.member "required" schema);
  assert_equal (`String "application/octet-stream")
    Yojson.Safe.Util.(
      schema |> member "properties" |> member "message[attachment]"
      |> member "contentMediaType")

(* What a client is told about a body that does not decode: each field by its wire key
   and what is wrong with it, never the OCaml path the derived decoder stopped at. *)
module Malformed_messages = struct
  module Kind = struct
    type t = Draft

    let to_yojson Draft = `String "draft"

    let of_yojson = function
      | `String "draft" -> Ok Draft
      | _ -> Error "kind must be draft"

    let t_openapi_schema = `Assoc [ ("type", `String "string") ]
  end

  type tag = { label : string } [@@deriving request_codec]

  type note = {
    title : string; [@key "noteTitle"]
    count : int option; [@default None]
    tags : tag list; [@default []]
  }
  [@@deriving request_codec]

  type converted = { name : string; [@validate blank_checked] size : int }
  [@@deriving request_codec]

  type lenient = { name : string }
  [@@deriving of_yojson { strict = false }, request_codec]

  type with_kind = { kind : Kind.t } [@@deriving request_codec]
end

let test_malformed_messages _ =
  let open Malformed_messages in
  let check codec body message details =
    match
      Api_codec.Request.decode_and_validate codec
        (Api_codec.Request.Json (Yojson.Safe.from_string body))
    with
    | Error (`Malformed (malformed : Request_error.malformed)) ->
        assert_equal ~msg:body ~printer:Fun.id message malformed.message;
        assert_equal ~msg:body ~printer:(String.concat "; ") details
          (List.map
             (fun ({ field; message } : Validation.error) -> field ^ ": " ^ message)
             malformed.details)
    | Ok _ | Error (`Invalid _) -> assert_failure (body ^ " was not malformed")
  in
  check note_codec "{}" "noteTitle is required" [ "noteTitle: is required" ];
  check note_codec {|{"noteTitle":1}|} "noteTitle must be a string, not an integer"
    [ "noteTitle: must be a string, not an integer" ];
  check note_codec {|{"noteTitle":"a","count":"x"}|}
    "count must be an integer or null, not a string"
    [ "count: must be an integer or null, not a string" ];
  (* A misspelled key is both missing and unknown, and both are reported. *)
  check note_codec {|{"noteTitel":"a"}|}
    "noteTitle is required, noteTitel is not an allowed property"
    [ "noteTitle: is required"; "noteTitel: is not an allowed property" ];
  check note_codec {|{"noteTitle":"a","tags":[{"label":"x"},{}]}|}
    "tags[1].label is required"
    [ "tags[1].label: is required" ];
  check note_codec "[]" "the body must be an object, not an array" [];
  (* The generated wire record of a converting type is named as little. *)
  check converted_codec {|{"size":true}|}
    "name is required, size must be an integer, not a boolean"
    [ "name: is required"; "size: must be an integer, not a boolean" ];
  (match
     Api_codec.Request.decode_and_validate converted_codec
       (Api_codec.Request.Json (`Assoc [ ("name", `String "a"); ("size", `Int 2) ]))
   with
  | Ok { name; size } -> assert_equal ("a", 2) (name, size)
  | Error _ -> assert_failure "a valid body was rejected");
  (* A lenient decoder ignores unknown fields, so they are not blamed. *)
  check lenient_codec {|{"extra":1}|} "name is required" [ "name: is required" ];
  (* A message its author wrote is kept. *)
  check with_kind_codec {|{"kind":"x"}|} "kind must be draft" [];
  (* The schema accepts [1.0] as an integer and the decoder does not. *)
  check note_codec {|{"noteTitle":"a","count":1.0}|}
    "the body does not match the documented schema" []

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
           "self-contained, @wire, non-string @validate, type t"
           >:: test_self_contained_wire_and_non_string_validate;
           "derived form codec" >:: test_derived_form_codec;
           "malformed body messages" >:: test_malformed_messages;
         ])

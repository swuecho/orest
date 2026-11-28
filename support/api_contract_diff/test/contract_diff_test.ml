open OUnit2

let string_schema = `Assoc [ ("type", `String "string") ]
let integer_schema = `Assoc [ ("type", `String "integer") ]

(* A scalar carrying the generated-client annotations the diff must ignore. *)
let branded_schema name =
  `Assoc
    [
      ("type", `String "string");
      ("x-component-name", `String name);
      ("x-brand", `Bool true);
    ]

let operation ?(parameters = []) ?request_body ?(responses = [])
    ?(security = Api_contract.No_security) ~meth ~path ~operation_id () :
    Api_contract.operation =
  {
    meth;
    path;
    tags = [];
    summary = "";
    summary_explicit = false;
    description = None;
    operation_id;
    deprecated = false;
    parameters;
    request_body;
    responses;
    security;
  }

let parameter ?(required = false) ?(location = `Query) name schema :
    Api_contract.parameter =
  { name; location; required; description = None; schema }

let response status schema : Api_contract.response =
  {
    status;
    description = "";
    schema = Some schema;
    media_types = Api_contract.json_media_types;
    headers = [];
  }

let base =
  operation ~meth:`GET ~path:"/entries/:id" ~operation_id:"getEntry"
    ~parameters:[ parameter ~required:true ~location:`Path "id" string_schema ]
    ~responses:[ response "200" string_schema ]
    ()

let breaking changes =
  List.filter Api_contract_diff.is_breaking changes
  |> List.map (fun (change : Api_contract_diff.change) -> change.description)

let compatible changes =
  List.filter
    (fun (change : Api_contract_diff.change) ->
      not (Api_contract_diff.is_breaking change))
    changes
  |> List.map (fun (change : Api_contract_diff.change) -> change.description)

let diff old current = Api_contract_diff.diff ~old ~current
let test_identical _ = assert_equal [] (diff [ base ] [ base ])

let test_removed_operation _ =
  assert_equal [ "removed operation" ] (breaking (diff [ base ] []))

let test_added_operation _ =
  assert_equal [ "added operation" ] (compatible (diff [] [ base ]))

let test_changed_method _ =
  let current = { base with meth = `POST } in
  assert_equal [ "changed HTTP method" ] (breaking (diff [ base ] [ current ]))

let test_changed_path _ =
  let current = { base with path = "/entries/:slug" } in
  assert_equal [ "changed path" ] (breaking (diff [ base ] [ current ]))

let test_added_required_parameter _ =
  let current =
    {
      base with
      parameters = base.parameters @ [ parameter ~required:true "limit" integer_schema ];
    }
  in
  assert_equal
    [ "added query parameter \"limit\"" ]
    (breaking (diff [ base ] [ current ]))

let test_added_optional_parameter _ =
  let current =
    { base with parameters = base.parameters @ [ parameter "q" string_schema ] }
  in
  assert_equal
    [ "added query parameter \"q\"" ]
    (compatible (diff [ base ] [ current ]))

let test_parameter_made_required _ =
  let old =
    { base with parameters = [ parameter ~location:`Path "id" string_schema ] }
  in
  assert_equal
    [ "path parameter \"id\" is now required" ]
    (breaking (diff [ old ] [ base ]))

let test_removed_parameter_is_compatible _ =
  let current = { base with parameters = [] } in
  assert_equal
    [ "removed path parameter \"id\"" ]
    (compatible (diff [ base ] [ current ]))

let test_changed_parameter_schema _ =
  let current =
    {
      base with
      parameters = [ parameter ~required:true ~location:`Path "id" integer_schema ];
    }
  in
  assert_equal
    [ "path parameter \"id\" changed schema" ]
    (breaking (diff [ base ] [ current ]))

let test_brand_annotation_is_ignored _ =
  let plain =
    {
      base with
      parameters = [ parameter ~required:true ~location:`Path "id" string_schema ];
      responses = [ response "200" string_schema ];
    }
  in
  let current =
    {
      base with
      parameters =
        [ parameter ~required:true ~location:`Path "id" (branded_schema "EntryId") ];
      responses = [ response "200" (branded_schema "EntryId") ];
    }
  in
  assert_equal [] (diff [ plain ] [ current ]);
  assert_equal [] (diff [ current ] [ plain ])

let test_brand_does_not_hide_a_real_change _ =
  let branded = `Assoc [ ("type", `String "integer"); ("x-brand", `Bool true) ] in
  let current =
    { base with parameters = [ parameter ~required:true ~location:`Path "id" branded ] }
  in
  assert_equal
    [ "path parameter \"id\" changed schema" ]
    (breaking (diff [ base ] [ current ]))

let test_snapshot_ignores_brand_annotation _ =
  let branded =
    {
      base with
      parameters =
        [ parameter ~required:true ~location:`Path "id" (branded_schema "EntryId") ];
      responses = [ response "200" (branded_schema "EntryId") ];
    }
  in
  assert_equal
    (Api_contract_diff.Snapshot.to_yojson [ base ])
    (Api_contract_diff.Snapshot.to_yojson [ branded ])

let test_snapshot_ignores_key_order _ =
  let ordered =
    `Assoc
      [
        ("type", `String "object");
        ("properties", `Assoc [ ("a", string_schema); ("b", integer_schema) ]);
      ]
  in
  let reordered =
    `Assoc
      [
        ("properties", `Assoc [ ("b", integer_schema); ("a", string_schema) ]);
        ("type", `String "object");
      ]
  in
  assert_equal
    (Api_contract_diff.Snapshot.to_yojson
       [ { base with responses = [ response "200" ordered ] } ])
    (Api_contract_diff.Snapshot.to_yojson
       [ { base with responses = [ response "200" reordered ] } ])

let test_added_required_body _ =
  let current =
    {
      base with
      request_body =
        Some
          {
            Api_contract.required = true;
            schema = string_schema;
            media_types = Api_contract.json_media_types;
          };
    }
  in
  assert_equal [ "added a request body" ] (breaking (diff [ base ] [ current ]))

let test_removed_success_response _ =
  let current = { base with responses = [] } in
  assert_equal [ "removed response 200" ] (breaking (diff [ base ] [ current ]))

let test_removed_error_response_is_compatible _ =
  let old =
    {
      base with
      responses = [ response "200" string_schema; response "409" string_schema ];
    }
  in
  assert_equal [ "removed response 409" ] (compatible (diff [ old ] [ base ]))

let test_security_now_required _ =
  let scheme : Api_contract.security_scheme =
    {
      scheme_name = "TokenAuth";
      scheme_kind = Header_token;
      header_scheme = "Token";
      description = "";
    }
  in
  let current = { base with security = Api_contract.Required_token scheme } in
  assert_equal
    [ "authentication is now required" ]
    (breaking (diff [ base ] [ current ]))

let test_snapshot_round_trip _ =
  let operations = [ base; { base with operation_id = "other" } ] in
  match
    Api_contract_diff.Snapshot.of_yojson
      (Api_contract_diff.Snapshot.to_yojson operations)
  with
  | Error message -> assert_failure message
  | Ok restored ->
      assert_equal [] (diff (Api_contract_diff.Snapshot.digest operations) restored)

let test_snapshot_detects_a_change _ =
  let before = Api_contract_diff.Snapshot.to_yojson [ base ] in
  let current = { base with path = "/entries/:slug" } in
  match Api_contract_diff.Snapshot.of_yojson before with
  | Error message -> assert_failure message
  | Ok restored ->
      assert_equal [ "changed path" ]
        (breaking (diff restored (Api_contract_diff.Snapshot.digest [ current ])))

let form_media_types = [ "application/x-www-form-urlencoded"; "multipart/form-data" ]

let body media_types : Api_contract.request_body =
  { required = true; schema = string_schema; media_types }

(* A form endpoint's body media types are part of the contract: a client that sends a
   media type the server stops accepting breaks, one it newly accepts does not. *)
let test_request_media_types _ =
  let json = { base with request_body = Some (body Api_contract.json_media_types) } in
  let form = { base with request_body = Some (body form_media_types) } in
  let urlencoded =
    { base with request_body = Some (body [ "application/x-www-form-urlencoded" ]) }
  in
  assert_equal
    [ "request body no longer accepts application/json" ]
    (breaking (diff [ json ] [ form ]));
  assert_equal
    [ "request body no longer accepts multipart/form-data" ]
    (breaking (diff [ form ] [ urlencoded ]));
  assert_equal
    [ "request body now accepts multipart/form-data" ]
    (compatible (diff [ urlencoded ] [ form ]))

(* A handler-built [default] response is the operation's success: a media type a
   client never received is breaking, and so is removing the response. *)
let test_default_response_media_types _ =
  let rendered media_types =
    {
      base with
      responses =
        [ { (response "default" string_schema) with Api_contract.media_types } ];
    }
  in
  let html = rendered [ "text/html" ] in
  let with_stream = rendered [ "text/html"; "text/vnd.turbo-stream.html" ] in
  assert_equal
    [ "response default may now be text/vnd.turbo-stream.html" ]
    (breaking (diff [ html ] [ with_stream ]));
  assert_equal [] (breaking (diff [ with_stream ] [ html ]));
  assert_equal
    [ "removed response default" ]
    (breaking (diff [ html ] [ { base with responses = [] } ]))

(* JSON media types are the default and are not written, so an existing baseline does
   not change; any other media types survive a round trip, as does a cookie scheme. *)
let test_snapshot_media_types_and_cookie _ =
  let json = { base with request_body = Some (body Api_contract.json_media_types) } in
  let rec written = function
    | `Assoc fields ->
        List.mem_assoc "mediaTypes" fields
        || List.exists (fun (_, value) -> written value) fields
    | `List values -> List.exists written values
    | _ -> false
  in
  assert_bool "JSON media types are not written"
    (not (written (Api_contract_diff.Snapshot.to_yojson [ json ])));
  let scheme : Api_contract.security_scheme =
    {
      scheme_name = "sessionAuth";
      scheme_kind = Cookie_token "session_token";
      header_scheme = "";
      description = "";
    }
  in
  let rendered =
    {
      base with
      request_body = Some (body form_media_types);
      responses =
        [
          {
            (response "default" string_schema) with
            Api_contract.media_types = [ "text/html" ];
          };
        ];
      security = Api_contract.Required_token scheme;
    }
  in
  match
    Api_contract_diff.Snapshot.of_yojson
      (Api_contract_diff.Snapshot.to_yojson [ rendered ])
  with
  | Error message -> assert_failure message
  | Ok restored ->
      assert_equal [] (diff (Api_contract_diff.Snapshot.digest [ rendered ]) restored);
      let other_cookie =
        {
          rendered with
          security =
            Api_contract.Required_token
              { scheme with scheme_kind = Cookie_token "remember_token" };
        }
      in
      assert_equal
        [ "security scheme changed from \"sessionAuth\" to \"sessionAuth\"" ]
        (breaking (diff restored (Api_contract_diff.Snapshot.digest [ other_cookie ])))

let suite =
  "contract diff"
  >::: [
         "identical" >:: test_identical;
         "removed operation" >:: test_removed_operation;
         "added operation" >:: test_added_operation;
         "changed method" >:: test_changed_method;
         "changed path" >:: test_changed_path;
         "added required parameter" >:: test_added_required_parameter;
         "added optional parameter" >:: test_added_optional_parameter;
         "parameter made required" >:: test_parameter_made_required;
         "removed parameter is compatible" >:: test_removed_parameter_is_compatible;
         "changed parameter schema" >:: test_changed_parameter_schema;
         "brand annotation is ignored" >:: test_brand_annotation_is_ignored;
         "brand does not hide a real change" >:: test_brand_does_not_hide_a_real_change;
         "snapshot ignores brand annotation" >:: test_snapshot_ignores_brand_annotation;
         "snapshot ignores key order" >:: test_snapshot_ignores_key_order;
         "added required body" >:: test_added_required_body;
         "removed success response" >:: test_removed_success_response;
         "removed error response is compatible"
         >:: test_removed_error_response_is_compatible;
         "security now required" >:: test_security_now_required;
         "snapshot round trip" >:: test_snapshot_round_trip;
         "snapshot detects a change" >:: test_snapshot_detects_a_change;
         "request media types" >:: test_request_media_types;
         "default response media types" >:: test_default_response_media_types;
         "snapshot media types and cookie" >:: test_snapshot_media_types_and_cookie;
       ]

let () = run_test_tt_main suite

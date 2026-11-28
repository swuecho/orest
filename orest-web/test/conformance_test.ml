open OUnit2

let response_schema =
  `Assoc
    [
      ("type", `String "object");
      ("properties", `Assoc [ ("id", `Assoc [ ("type", `String "string") ]) ]);
      ("required", `List [ `String "id" ]);
      ("additionalProperties", `Bool false);
    ]

let operation () : Api_contract.operation =
  {
    meth = `GET;
    path = "/items/:id";
    tags = [];
    summary = "";
    summary_explicit = false;
    description = None;
    operation_id = "getItem";
    deprecated = false;
    parameters = [];
    request_body = None;
    responses =
      [
        {
          Api_contract.status = "200";
          description = "";
          schema = Some response_schema;
          media_types = Api_contract.json_media_types;
          headers = [];
        };
      ];
    security = Api_contract.No_security;
  }

let operations = [ operation () ]

let handler body =
  Router.router
    [
      Router.get "/items/:id" (fun _request -> Lwt.return (Http.json ~status:`OK body));
    ]

let test_find_operation _ =
  assert_bool "matches a concrete path"
    (Conformance.find_operation operations ~method_:`GET ~target:"/items/42" <> None);
  assert_bool "ignores the query string"
    (Conformance.find_operation operations ~method_:`GET ~target:"/items/42?verbose=1"
    <> None);
  assert_bool "rejects the wrong method"
    (Conformance.find_operation operations ~method_:`POST ~target:"/items/42" = None);
  assert_bool "rejects the wrong path"
    (Conformance.find_operation operations ~method_:`GET ~target:"/items" = None)

let test_send_accepts_conformant_response _ =
  ignore (Conformance.send (handler {|{"id":"42"}|}) operations "/items/42")

let test_send_rejects_drifted_response _ =
  assert_raises (Failure "contract conformance:\ngetItem response: $.id: is required")
    (fun () -> ignore (Conformance.send (handler {|{}|}) operations "/items/42"))

let test_send_rejects_extra_field _ =
  assert_raises
    (Failure
       "contract conformance:\ngetItem response: $.extra: is not an allowed property")
    (fun () ->
      ignore
        (Conformance.send (handler {|{"id":"42","extra":true}|}) operations "/items/42"))

let test_check_request _ =
  let request_body =
    {
      Api_contract.schema = response_schema;
      required = true;
      media_types = Api_contract.json_media_types;
    }
  in
  let operation =
    { (operation ()) with meth = `POST; request_body = Some request_body }
  in
  let failures =
    Conformance.check_request [ operation ] ~method_:`POST ~target:"/items/42"
      ~json:(Some {|{}|})
  in
  assert_equal
    [ "getItem request: $.id: is required" ]
    (List.map (Format.asprintf "%a" Conformance.pp_failure) failures)

let test_undocumented_status_fails _ =
  let failures =
    Conformance.check_response operations ~method_:`GET ~target:"/items/42" ~status:500
      ~body:{|{}|}
  in
  assert_equal
    [ "getItem response: $: status 500 is not documented" ]
    (List.map (Format.asprintf "%a" Conformance.pp_failure) failures);
  (* Server-level 304 on GET and 429 are allowed without per-operation documentation. *)
  assert_equal []
    (Conformance.check_response operations ~method_:`GET ~target:"/items/42" ~status:304
       ~body:"");
  assert_equal []
    (Conformance.check_response operations ~method_:`GET ~target:"/items/42" ~status:429
       ~body:{|{"error":"too many requests","code":"too_many_requests"}|});
  (* A POST cannot produce a conditional-GET 304 unless documented. *)
  let post_op = { (operation ()) with meth = `POST } in
  assert_equal
    [ "getItem response: $: status 304 is not documented" ]
    (List.map
       (Format.asprintf "%a" Conformance.pp_failure)
       (Conformance.check_response [ post_op ] ~method_:`POST ~target:"/items/42"
          ~status:304 ~body:""));
  (* A "default" response (such as Response.http) accepts any status. *)
  let default_op =
    {
      (operation ()) with
      responses =
        [
          {
            Api_contract.status = "default";
            description = "Rendered";
            schema = None;
            media_types = [ "text/html" ];
            headers = [];
          };
        ];
    }
  in
  assert_equal []
    (Conformance.check_response [ default_op ] ~method_:`GET ~target:"/items/42"
       ~status:302 ~body:"")

let suite =
  "conformance"
  >::: [
         "find operation" >:: test_find_operation;
         "accepts a conformant response" >:: test_send_accepts_conformant_response;
         "rejects a drifted response" >:: test_send_rejects_drifted_response;
         "rejects an extra field" >:: test_send_rejects_extra_field;
         "checks a request body" >:: test_check_request;
         "rejects an undocumented status" >:: test_undocumented_status_fails;
       ]

let () = run_test_tt_main suite

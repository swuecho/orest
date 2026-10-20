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
  Dream.router [ Dream.get "/items/:id" (fun _request -> Dream.json body) ]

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

let test_undocumented_status_is_skipped _ =
  assert_equal []
    (Conformance.check_response operations ~method_:`GET ~target:"/items/42" ~status:500
       ~body:{|{}|})

let suite =
  "conformance"
  >::: [
         "find operation" >:: test_find_operation;
         "accepts a conformant response" >:: test_send_accepts_conformant_response;
         "rejects a drifted response" >:: test_send_rejects_drifted_response;
         "rejects an extra field" >:: test_send_rejects_extra_field;
         "checks a request body" >:: test_check_request;
         "skips an undocumented status" >:: test_undocumented_status_is_skipped;
       ]

let () = run_test_tt_main suite

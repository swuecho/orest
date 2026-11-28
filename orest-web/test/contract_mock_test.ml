open OUnit2

let response_schema =
  `Assoc
    [
      ("type", `String "object");
      ("properties", `Assoc [ ("id", `Assoc [ ("type", `String "string") ]) ]);
      ("required", `List [ `String "id" ]);
    ]

let operation ~meth ~path ~operation_id ~status () : Api_contract.operation =
  {
    meth;
    path;
    tags = [];
    summary = "";
    summary_explicit = false;
    description = None;
    operation_id;
    deprecated = false;
    parameters = [];
    request_body = None;
    responses =
      [
        {
          Api_contract.status;
          description = "";
          schema = Some response_schema;
          media_types = Api_contract.json_media_types;
          headers = [];
        };
      ];
    security = Api_contract.No_security;
  }

let operations =
  [
    operation ~meth:`GET ~path:"/items/:id" ~operation_id:"getItem" ~status:"200" ();
    operation ~meth:`POST ~path:"/items" ~operation_id:"createItem" ~status:"201" ();
  ]

let handler = Contract_mock.handler operations

let test_example_object _ =
  assert_equal
    (`Assoc [ ("id", `String "string") ])
    (Contract_mock.example response_schema)

let test_get _ =
  let reply = Http_harness.send handler "/items/42" in
  assert_equal 200 reply.status;
  assert_equal (`Assoc [ ("id", `String "string") ]) (Http_harness.json reply)

let test_post _ =
  let reply = Http_harness.send handler ~method_:`POST "/items" in
  assert_equal 201 reply.status

let test_not_found _ =
  let reply = Http_harness.send handler "/nowhere" in
  assert_equal 404 reply.status

let suite =
  "contract mock"
  >::: [
         "example object" >:: test_example_object;
         "get" >:: test_get;
         "post" >:: test_post;
         "not found" >:: test_not_found;
       ]

let () = run_test_tt_main suite

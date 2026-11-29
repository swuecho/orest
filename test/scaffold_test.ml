(* The printed skeletons compile (this file links them) and describe the operations
   their names promise. *)

open OUnit2

let contract endpoint =
  let contract = Orest_web.Endpoint.contract endpoint in
  (contract.Openapi.Api_contract.meth, contract.path, contract.operation_id)

let test_endpoint_skeletons _ =
  assert_equal
    [
      (`GET, "/widgets/:id", "getWidget");
      (`GET, "/widgets", "listWidgets");
      (`POST, "/widgets", "createWidget");
      (`PUT, "/widgets/:id", "updateWidget");
      (`DELETE, "/widgets/:id", "deleteWidget");
    ]
    (List.map contract
       Scaffold_skeleton.
         [ get_widget; list_widgets; create_widget; update_widget; delete_widget ])

let test_dto_skeleton _ =
  let encoded =
    Api_codec.Response.encode Scaffold_skeleton.widget_response
      { Scaffold_skeleton.id = 1; name = "Sprocket" }
  in
  assert_equal (`Assoc [ ("id", `Int 1); ("name", `String "Sprocket") ]) encoded

let () =
  run_test_tt_main
    ("scaffold"
    >::: [
           "endpoint skeletons" >:: test_endpoint_skeletons;
           "dto skeleton" >:: test_dto_skeleton;
         ])

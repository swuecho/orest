open OUnit2

let schema = `Assoc [ ("type", `String "string") ]

let policy message =
  Endpoint.json_policy ~schema
    ~error_body:(fun _ -> `String message)
    ~request_error_body:(fun _ -> `String message)
    ()

let group =
  Endpoint.group ~prefix:[ "api"; "items" ] ~tags:[ "Items" ]
    ~policy:(policy "group error") ()

let response = Endpoint.json_response ~description:"Item" Api_codec.Response.string
let id = Route.param ~name:"id" Request_decoder.Codec.int64

let get ?tags ?policy operation_id handler =
  Endpoint.Json.get ~group ?tags ?policy
    Route.(root /: id)
    handler ~auth:Authentication.public ~request:Endpoint.no_request ~summary:"Get"
    ~operation_id ~response

let test_prefix_and_overrides _ =
  let endpoint = get "get" (fun id _ -> App_effect.return (Int64.to_string id)) in
  let contract = Endpoint.contract endpoint in
  assert_equal "/api/items/:id" contract.path;
  assert_equal [ "Items" ] contract.tags;
  let handler = Dream.router (Endpoint.dream_routes [ endpoint ]) in
  let reply = Http_harness.send handler "/api/items/42" in
  assert_equal 200 reply.status;
  assert_equal (`String "42") (Http_harness.json reply);
  let invalid = Http_harness.send handler "/api/items/no" in
  assert_equal 422 invalid.status;
  assert_equal (`String "group error") (Http_harness.json invalid);
  let overridden =
    get ~tags:[ "Special" ] ~policy:(policy "override") "override" (fun _ _ ->
        App_effect.fail (App_error.Not_found "item"))
  in
  assert_equal [ "Special" ] (Endpoint.contract overridden).tags;
  let reply =
    Http_harness.send
      (Dream.router (Endpoint.dream_routes [ overridden ]))
      "/api/items/1"
  in
  assert_equal 404 reply.status;
  assert_equal (`String "override") (Http_harness.json reply);
  let cleared = get ~tags:[] "clear" (fun _ _ -> App_effect.return "ok") in
  assert_equal [] (Endpoint.contract cleared).tags

let test_body_and_no_content _ =
  let create =
    Endpoint.Json.post ~group Route.root
      (fun context -> App_effect.return (Handler_context.body context))
      ~auth:Authentication.public ~request:Endpoint.no_request ~summary:"Create"
      ~operation_id:"create" ~response
      ~body:
        (Api_codec.Request.identity ~schema ~decode:(function
          | `String value -> Ok value
          | _ -> Error "expected string"))
  in
  let delete =
    Endpoint.No_content.delete ~group
      Route.(root /: id)
      (fun _ _ -> App_effect.return ())
      ~auth:Authentication.public ~request:Endpoint.no_request ~summary:"Delete"
      ~operation_id:"delete"
  in
  let handler = Dream.router (Endpoint.dream_routes [ create; delete ]) in
  let malformed = Http_harness.send handler ~method_:`POST ~json:"{" "/api/items" in
  assert_equal 400 malformed.status;
  assert_equal (`String "group error") (Http_harness.json malformed);
  let valid =
    Http_harness.send handler ~method_:`POST ~json:"\"created\"" "/api/items"
  in
  assert_equal (`String "created") (Http_harness.json valid);
  assert_equal 204 (Http_harness.send handler ~method_:`DELETE "/api/items/1").status;
  assert_equal [ "Items" ] (Endpoint.contract delete).tags

let rejects f =
  match f () with
  | _ -> assert_failure "expected Invalid_argument"
  | exception Invalid_argument _ -> ()

let test_construction _ =
  List.iter
    (fun segment -> rejects (fun () -> Endpoint.group ~prefix:[ segment ] ()))
    [ ""; "api/items"; ":id" ];
  let grouped = get "grouped" (fun _ _ -> App_effect.return "ok") in
  let standalone =
    Endpoint.Json.get
      Route.(root / "api" / "items" /: id)
      (fun _ _ -> App_effect.return "ok")
      ~auth:Authentication.public ~request:Endpoint.no_request ~summary:"Duplicate"
      ~operation_id:"standalone" ~response
  in
  rejects (fun () -> Endpoint.contracts [ grouped; standalone ])

let () =
  run_test_tt_main
    ("groups"
    >::: [
           "prefix and overrides" >:: test_prefix_and_overrides;
           "body and no content" >:: test_body_and_no_content;
           "construction" >:: test_construction;
         ])

open OUnit2

let schema = `Assoc [ ("type", `String "string") ]

let policy message =
  Error_policy.make ~schema
    ~error_body:(fun _ -> `String message)
    ~request_error_body:(fun _ -> `String message)
    ()

let group = Group.make ~tags:[ "Items" ] ~policy:(policy "group error") ()
let items route = Route.scope Route.(root / "api" / "items") route
let response = Response.json ~description:"Item" Api_codec.Response.string
let id = Route.param ~name:"id" Scalar_codec.int64

let get ?tags ?policy operation_id handler =
  Endpoint.get ~group ?tags ?policy
    (items Route.(root /: id))
    handler ~auth:Authentication.public ~summary:"Get" ~operation_id ~response

let test_scope_and_overrides _ =
  let endpoint = get "get" (fun id _ _ -> App_effect.return (Int64.to_string id)) in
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
    get ~tags:[ "Special" ] ~policy:(policy "override") "override" (fun _ _ _ ->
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
  let cleared = get ~tags:[] "clear" (fun _ _ _ -> App_effect.return "ok") in
  assert_equal [] (Endpoint.contract cleared).tags

let test_body_and_no_content _ =
  let create =
    Endpoint.post ~group (items Route.root)
      (fun _ body _ -> App_effect.return body)
      ~auth:Authentication.public ~summary:"Create" ~operation_id:"create" ~response
      ~body:
        (Api_codec.Request.identity ~schema ~decode:(function
          | `String value -> Ok value
          | _ -> Error "expected string"))
  in
  let delete =
    Endpoint.delete ~group
      (items Route.(root /: id))
      (fun _ _ _ -> App_effect.return ())
      ~auth:Authentication.public ~summary:"Delete" ~operation_id:"delete"
      ~response:(Response.no_content ())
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
  let grouped = get "grouped" (fun _ _ _ -> App_effect.return "ok") in
  let standalone =
    Endpoint.get
      Route.(root / "api" / "items" /: id)
      (fun _ _ _ -> App_effect.return "ok")
      ~auth:Authentication.public ~summary:"Duplicate" ~operation_id:"standalone"
      ~response
  in
  rejects (fun () -> Endpoint.contracts [ grouped; standalone ])

let () =
  run_test_tt_main
    ("groups"
    >::: [
           "scope and overrides" >:: test_scope_and_overrides;
           "body and no content" >:: test_body_and_no_content;
           "construction" >:: test_construction;
         ])

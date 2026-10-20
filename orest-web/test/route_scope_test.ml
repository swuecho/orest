(* [Route.scope] names a shared prefix route once. These tests pin the two properties a
   reader relies on: the prefix parameters lead the handler, and a parameter declared on
   both sides is rejected at construction rather than shadowed at request time. *)

open OUnit2

let project_id = Route.param ~name:"project" Scalar_codec.int64
let item_id = Route.param ~name:"id" Scalar_codec.int64
let response = Response.json ~description:"Item" Api_codec.Response.string
let scope route = Route.scope Route.(root /: project_id) route

let test_pattern_and_parameters _ =
  let route = scope Route.(root / "items" /: item_id) in
  assert_equal "/:project/items/:id" (Route.pattern route);
  let names =
    Route.parameters route
    |> List.map (fun (parameter : Api_contract.parameter) ->
        (parameter.name, parameter.location))
  in
  assert_equal [ ("project", `Path); ("id", `Path) ] names

let test_prefix_parameter_leads_handler _ =
  let endpoint =
    Endpoint.implement ~auth:Authentication.public
      (Spec.get ~summary:"Get" ~operation_id:"getItem" ~response
         ~security:Authentication.Security.public
         (scope Route.(root / "items" /: item_id)))
      (fun project id _ () -> App_effect.return (Printf.sprintf "%Ld/%Ld" project id))
  in
  assert_equal "/:project/items/:id" (Endpoint.contract endpoint).path;
  let handler = Dream.router (Dream_adapter.routes [ endpoint ]) in
  let reply = Http_harness.send handler "/7/items/42" in
  assert_equal 200 reply.status;
  assert_equal (`String "7/42") (Http_harness.json reply)

let test_nested_scopes _ =
  let route =
    Route.scope
      Route.(root /: item_id)
      (Route.scope Route.(root /: project_id) Route.(root / "items"))
  in
  assert_equal "/:id/:project/items" (Route.pattern route)

let rejects f =
  match f () with
  | _ -> assert_failure "expected Invalid_argument"
  | exception Invalid_argument _ -> ()

let test_duplicate_parameter _ =
  rejects (fun () -> scope Route.(root /: project_id));
  rejects (fun () ->
      Route.scope Route.(root /: project_id) Route.(root /: item_id /: project_id))

let () =
  run_test_tt_main
    ("route scope"
    >::: [
           "pattern and parameters" >:: test_pattern_and_parameters;
           "prefix parameter leads handler" >:: test_prefix_parameter_leads_handler;
           "nested scopes" >:: test_nested_scopes;
           "duplicate parameter" >:: test_duplicate_parameter;
         ])

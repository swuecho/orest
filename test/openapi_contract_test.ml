open OUnit2

(* The assembled application contract is the input to the generated TypeScript client
   and the documentation page, so its structure is verified end to end here. *)

let operations () = App.contracts ()

let by_operation_id operations =
  List.sort
    (fun (left : Api_contract.operation) (right : Api_contract.operation) ->
      String.compare left.operation_id right.operation_id)
    operations

(* The tools read the contract from the specs; the server serves the implemented
   endpoints. [Api_specs.all] is generated from the spec interfaces, so a spec that no
   controller implements, or an endpoint implemented from a spec declared elsewhere,
   would make the two disagree. *)
let test_specs_match_the_served_endpoints _ =
  assert_equal
    (by_operation_id (Endpoint.contracts (Harness.contract_endpoints ())))
    (by_operation_id (operations ()))

let document () =
  let config = Harness.config () in
  operations ()
  |> Openapi_document.json ~title:App.api_title
       ~servers:[ Config.Public_url.to_string config.public_api_url ]

let test_app_contract_is_structurally_valid _ =
  match Orest_web_testing.Openapi_assert.errors (document ()) with
  | [] -> ()
  | errors -> assert_failure ("\n" ^ String.concat "\n" errors)

(* The mock server answers with {!Contract_mock.example}, so validating that example
   against the schema it was generated from checks the generator every consumer relies
   on, across every documented endpoint. *)
let test_mock_examples_are_schema_valid _ =
  let success_schema (operation : Api_contract.operation) =
    List.find_map
      (fun (response : Api_contract.response) ->
        match (int_of_string_opt response.status, response.schema) with
        | Some status, Some schema when status >= 200 && status < 300 -> Some schema
        | _ -> None)
      operation.responses
  in
  let failures =
    List.filter_map
      (fun (operation : Api_contract.operation) ->
        match success_schema operation with
        | None -> None
        | Some schema -> (
            match Json_schema.validate ~schema (Contract_mock.example schema) with
            | Ok () -> None
            | Error errors ->
                Some
                  (Printf.sprintf "%s: %s" operation.operation_id
                     (String.concat "; "
                        (List.map (Format.asprintf "%a" Json_schema.pp_error) errors)))))
      (operations ())
  in
  assert_equal [] failures

let paths document =
  match document with
  | `Assoc fields -> (
      match List.assoc_opt "paths" fields with
      | Some (`Assoc paths) -> List.map fst paths
      | _ -> assert_failure "paths is not an object")
  | _ -> assert_failure "document is not an object"

let test_contract_includes_the_documented_surface _ =
  let paths = paths (document ()) in
  List.iter
    (fun path -> assert_bool ("missing " ^ path) (List.mem path paths))
    [
      "/api/users";
      "/api/users/login";
      "/api/user";
      "/api/me";
      "/api/teams";
      "/api/projects";
      "/api/projects/{project}/entries";
      "/api/projects/{project}/tags";
      "/health/live";
      "/health/ready";
    ]

let suite =
  "openapi-contract"
  >::: [
         "specs match the served endpoints" >:: test_specs_match_the_served_endpoints;
         "app contract is structurally valid"
         >:: test_app_contract_is_structurally_valid;
         "mock examples satisfy the schema they were generated from"
         >:: test_mock_examples_are_schema_valid;
         "contract includes the documented surface"
         >:: test_contract_includes_the_documented_surface;
       ]

let () = run_test_tt_main suite

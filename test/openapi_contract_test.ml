open OUnit2

(* The assembled application contract is the input to the generated TypeScript client
   and the documentation page, so its structure is verified end to end here. *)

let document () =
  let config = Harness.config () in
  App.endpoints ~runtime:(Harness.runtime ~config ()) (Fake_ports.create ())
  |> Endpoint.contracts
  |> Openapi_document.json ~title:App.api_title
       ~servers:[ Config.Public_url.to_string config.public_api_url ]

let test_app_contract_is_structurally_valid _ =
  match Orest_web_testing.Openapi_assert.errors (document ()) with
  | [] -> ()
  | errors -> assert_failure ("\n" ^ String.concat "\n" errors)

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
         "app contract is structurally valid"
         >:: test_app_contract_is_structurally_valid;
         "contract includes the documented surface"
         >:: test_contract_includes_the_documented_surface;
       ]

let () = run_test_tt_main suite

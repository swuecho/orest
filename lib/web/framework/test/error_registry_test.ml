open OUnit2

(* The application-error registry is an immutable value, so this suite can run alongside
   the others without process isolation. *)

let registry =
  Error_policy.empty_registry
  |> Error_policy.register ~name:"quota_exceeded" ~status:`Payment_Required
       ~description:"Workspace quota exceeded"

let error = App_error.application ~name:"quota_exceeded" ~message:"quota exceeded"

let test_status_and_message _ =
  assert_equal `Payment_Required (Error_policy.status_of_error ~registry error);
  assert_equal "quota exceeded" (Error_policy.error_message error)

let test_response_status _ =
  let request = Dream.request "" in
  let response = Error_policy.respond_error ~registry request error |> Lwt_main.run in
  assert_equal `Payment_Required (Dream.status response)

let test_registered_errors_lists_the_entry _ =
  assert_equal
    [ ("quota_exceeded", `Payment_Required, "Workspace quota exceeded") ]
    (Error_policy.registered_errors registry)

let test_catalogue_includes_registered_status _ =
  let statuses =
    List.map
      (fun (status, _) -> Dream.status_to_int status)
      (Error_policy.error_catalogue ~registry ())
  in
  assert_bool "registered status is documented" (List.mem 402 statuses)

let test_endpoint_documents_registered_status _ =
  let response =
    Endpoint.json_response ~description:"Ok"
      (Api_codec.Response.make
         ~schema:(`Assoc [ ("type", `String "string") ])
         ~encode:(fun value -> `String value))
  in
  let policy =
    Endpoint.policy
      ~error_responses:(Endpoint.error_responses ~registry ())
      ~respond_error:(fun request error ->
        Error_policy.respond_error ~registry request error)
      ()
  in
  let endpoint =
    Endpoint.Json.get
      Route.(root / "quota")
      (fun _context -> Lwt_result.return "ok")
      ~auth:Authentication.public ~policy ~summary:"Quota" ~operation_id:"getQuota"
      ~response
  in
  let statuses =
    List.map
      (fun (response : Api_contract.response) -> response.status)
      (Endpoint.contract endpoint).responses
  in
  assert_bool "402 is part of the contract" (List.mem "402" statuses)

let test_unregistered_application_error_is_internal _ =
  let unknown = App_error.application ~name:"not_registered" ~message:"nope" in
  assert_equal `Internal_Server_Error (Error_policy.status_of_error ~registry unknown)

let test_error_codes_are_stable _ =
  assert_equal "unauthorized" (Error_policy.error_code App_error.Missing_token);
  assert_equal "not_found" (Error_policy.error_code (App_error.Not_found "entry"));
  assert_equal "invalid_input" (Error_policy.error_code (App_error.Invalid_input []));
  assert_equal "quota_exceeded" (Error_policy.error_code ~registry error);
  assert_equal "internal_error"
    (Error_policy.error_code (App_error.application ~name:"unknown" ~message:"x"));
  assert_equal "malformed_body"
    (Error_policy.request_error_code (Request_error.Malformed_body "x"))

let test_response_body_carries_code _ =
  let request = Dream.request "" in
  let body =
    Error_policy.respond_error ~registry request error
    |> Lwt_main.run |> Dream.body |> Lwt_main.run |> Yojson.Safe.from_string
  in
  match body with
  | `Assoc fields -> (
      match List.assoc_opt "code" fields with
      | Some (`String code) -> assert_equal "quota_exceeded" code
      | _ -> assert_failure "code missing from the error body")
  | _ -> assert_failure "expected an object body"

let test_schema_enumerates_registered_codes _ =
  let codes =
    match Error_policy.error_schema_for ~registry () with
    | `Assoc fields -> (
        match List.assoc_opt "properties" fields with
        | Some (`Assoc properties) -> (
            match List.assoc_opt "code" properties with
            | Some (`Assoc code) -> (
                match List.assoc_opt "enum" code with
                | Some (`List codes) ->
                    List.filter_map
                      (function `String code -> Some code | _ -> None)
                      codes
                | _ -> [])
            | _ -> [])
        | _ -> [])
    | _ -> []
  in
  assert_bool "registered code is documented" (List.mem "quota_exceeded" codes);
  assert_bool "framework code is documented" (List.mem "not_found" codes)

let test_reregistration_is_rejected _ =
  assert_raises
    (Invalid_argument
       "error \"quota_exceeded\" is already registered with a different status")
    (fun () ->
      ignore
        (Error_policy.register registry ~name:"quota_exceeded" ~status:`Conflict
           ~description:"x"))

let suite =
  "error-registry"
  >::: [
         "status and message" >:: test_status_and_message;
         "response status" >:: test_response_status;
         "registered errors are listed" >:: test_registered_errors_lists_the_entry;
         "catalogue includes the registered status"
         >:: test_catalogue_includes_registered_status;
         "endpoint documents the registered status"
         >:: test_endpoint_documents_registered_status;
         "error codes are stable" >:: test_error_codes_are_stable;
         "error body carries the code" >:: test_response_body_carries_code;
         "schema enumerates registered codes"
         >:: test_schema_enumerates_registered_codes;
         "unregistered error is internal"
         >:: test_unregistered_application_error_is_internal;
         "re-registration is rejected" >:: test_reregistration_is_rejected;
       ]

let () = run_test_tt_main suite

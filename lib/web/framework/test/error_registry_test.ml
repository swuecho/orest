open OUnit2

(* Application error registration is process-global, so this suite lives in its own
   executable: a status registered here must not leak into another suite's exact
   catalogue. *)

let () =
  Error_policy.register ~name:"quota_exceeded" ~status:`Payment_Required
    ~description:"Workspace quota exceeded" ()

let error = App_error.application ~name:"quota_exceeded" ~message:"quota exceeded"

let test_status_and_message _ =
  assert_equal `Payment_Required (Error_policy.status_of_error error);
  assert_equal "quota exceeded" (Error_policy.error_message error)

let test_response_status _ =
  let request = Dream.request "" in
  let response = Error_policy.respond_error request error |> Lwt_main.run in
  assert_equal `Payment_Required (Dream.status response)

let test_registered_errors_lists_the_entry _ =
  assert_equal
    [ ("quota_exceeded", `Payment_Required, "Workspace quota exceeded") ]
    (Error_policy.registered_errors ())

let test_catalogue_includes_registered_status _ =
  let statuses =
    List.map
      (fun (status, _) -> Dream.status_to_int status)
      (Error_policy.error_catalogue ())
  in
  assert_bool "registered status is documented" (List.mem 402 statuses)

let test_endpoint_documents_registered_status _ =
  let response =
    Endpoint.json_response ~description:"Ok"
      (Api_codec.Response.make
         ~schema:(`Assoc [ ("type", `String "string") ])
         ~encode:(fun value -> `String value))
  in
  let endpoint =
    Endpoint.Json.get
      Route.(root / "quota")
      (fun _context -> Lwt_result.return "ok")
      ~auth:Authentication.public ~request:Endpoint.no_request ~summary:"Quota"
      ~operation_id:"getQuota" ~response
  in
  let statuses =
    List.map
      (fun (response : Api_contract.response) -> response.status)
      (Endpoint.contract endpoint).responses
  in
  assert_bool "402 is part of the contract" (List.mem "402" statuses)

let test_unregistered_application_error_is_internal _ =
  let unknown = App_error.application ~name:"not_registered" ~message:"nope" in
  assert_equal `Internal_Server_Error (Error_policy.status_of_error unknown)

let test_reregistration_is_rejected _ =
  assert_raises
    (Invalid_argument
       "error \"quota_exceeded\" is already registered with a different status")
    (fun () ->
      Error_policy.register ~name:"quota_exceeded" ~status:`Conflict ~description:"x" ())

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
         "unregistered error is internal"
         >:: test_unregistered_application_error_is_internal;
         "re-registration is rejected" >:: test_reregistration_is_rejected;
       ]

let () = run_test_tt_main suite

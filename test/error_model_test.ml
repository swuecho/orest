open OUnit2

let uri = Uri.of_string "postgresql://user:secret-password@localhost/database"

let query_error ~sqlstate ~message =
  (Caqti_error.request_failed ~uri ~query:"SELECT sensitive_query"
     (Caqti_driver_postgresql.Result_error_msg { error_message = message; sqlstate })
    :> Caqti_error.t)

let infrastructure_failure = function
  | App_error.Infrastructure_failure failure -> failure
  | _ -> assert_failure "expected an infrastructure failure"

let contains ~substring value =
  let substring_length = String.length substring in
  let value_length = String.length value in
  let rec search offset =
    offset + substring_length <= value_length
    && (String.sub value offset substring_length = substring || search (offset + 1))
  in
  search 0

let test_connect_failure_is_unavailable _ =
  let error =
    Caqti_error.connect_failed ~uri (Caqti_error.Msg "connection refused")
    |> fun error ->
    Postgres_error.to_app_error ~operation:"database.connect" (error :> Caqti_error.t)
    |> infrastructure_failure
  in
  assert_equal App_error.Unavailable error.kind;
  assert_equal "postgresql" error.component;
  assert_equal "database.connect" error.operation;
  assert_bool "Caqti must redact database passwords from diagnostics"
    (not (contains ~substring:"secret-password" error.diagnostic))

let test_query_cancellation_is_timeout _ =
  let error =
    query_error ~sqlstate:"57014" ~message:"canceling statement due to timeout"
    |> Postgres_error.to_app_error ~operation:"articles.list"
    |> infrastructure_failure
  in
  assert_equal App_error.Timeout error.kind;
  assert_equal "articles.list" error.operation

let test_unique_violation_preserves_constraint _ =
  let error =
    query_error ~sqlstate:"23505"
      ~message:"duplicate key value violates unique constraint \"app_users_email_key\""
    |> Postgres_error.to_app_error ~operation:"users.create"
  in
  let failure = infrastructure_failure error in
  assert_equal (App_error.Constraint_violation (Some "app_users_email_key"))
    failure.kind;
  assert_equal (App_error.Conflict "email")
    (Postgres_error.known_conflict
       ~constraints:[ ("app_users_email_key", "email") ]
       error)

let test_unknown_database_failure_is_unexpected _ =
  let error =
    query_error ~sqlstate:"XX000" ~message:"internal database error"
    |> Postgres_error.to_app_error ~operation:"comments.list"
    |> infrastructure_failure
  in
  assert_equal App_error.Unexpected error.kind

let test_invalid_stored_value_is_structured_and_redacted _ =
  let raw_value = "private-invalid-email" in
  let failure =
    Stored_value.parse ~operation:"users.by_id" ~field:"email" Email.parse raw_value
    |> function
    | Error error -> infrastructure_failure error
    | Ok _ -> assert_failure "expected stored-value decoding to fail"
  in
  assert_equal "postgresql" failure.component;
  assert_equal "users.by_id" failure.operation;
  assert_equal App_error.Unexpected failure.kind;
  assert_bool "diagnostic should identify the invalid field"
    (contains ~substring:"email" failure.diagnostic);
  assert_bool "diagnostic must not expose the invalid stored value"
    (not (contains ~substring:raw_value failure.diagnostic))

let response renderer kind =
  let diagnostic = "private database diagnostic" in
  let error =
    App_error.infrastructure_failure ~component:"postgresql" ~operation:"articles.list"
      ~kind ~diagnostic
  in
  let request = Dream.request "" in
  let response = renderer request error |> Lwt_main.run in
  let body = Dream.body response |> Lwt_main.run in
  (Dream.status response, body, diagnostic)

let assert_redacted_response renderer expected_status kind =
  let status, body, diagnostic = response renderer kind in
  assert_equal (Dream.status_to_int expected_status) (Dream.status_to_int status);
  assert_bool "the HTTP response must not expose infrastructure diagnostics"
    (not (contains ~substring:diagnostic body))

let test_generic_http_status_and_redaction _ =
  assert_redacted_response Error_policy.respond_error `Service_Unavailable
    App_error.Unavailable;
  assert_redacted_response Error_policy.respond_error `Service_Unavailable
    App_error.Timeout;
  assert_redacted_response Error_policy.respond_error `Internal_Server_Error
    App_error.Unexpected

let test_realworld_http_status_and_redaction _ =
  assert_redacted_response Realworld_http.respond_error `Service_Unavailable
    App_error.Unavailable;
  assert_redacted_response Realworld_http.respond_error `Internal_Server_Error
    (App_error.Constraint_violation None)

let test_status_policy_is_shared _ =
  let request = Dream.request "" in
  let status responder error =
    responder request error |> Lwt_main.run |> Dream.status |> Dream.status_to_int
  in
  let application_errors =
    [
      App_error.invalid "field" "is invalid";
      App_error.Missing_token;
      App_error.Unauthorized;
      App_error.Invalid_credentials;
      App_error.Forbidden "article";
      App_error.Conflict "email";
      App_error.Not_found "article";
      App_error.infrastructure_failure ~component:"postgresql"
        ~operation:"articles.list" ~kind:App_error.Timeout ~diagnostic:"private";
    ]
  in
  List.iter
    (fun error ->
      let expected = Dream.status_to_int (Error_policy.status_of_error error) in
      assert_equal ~printer:string_of_int expected
        (status Error_policy.respond_error error);
      assert_equal ~printer:string_of_int expected
        (status Realworld_http.respond_error error))
    application_errors;
  assert_equal
    [ 422; 401; 401; 401; 403; 409; 404; 503 ]
    (List.map
       (fun error -> Dream.status_to_int (Error_policy.status_of_error error))
       application_errors);
  let request_errors =
    [ Request_error.Payload_too_large; Request_error.Unsupported_media_type ]
  in
  List.iter
    (fun error ->
      let expected = Dream.status_to_int (Error_policy.status_of_request_error error) in
      assert_equal ~printer:string_of_int expected
        (status Error_policy.respond_request_error error);
      assert_equal ~printer:string_of_int expected
        (status Realworld_http.respond_request_error error))
    request_errors;
  (* The RealWorld specification is the one documented deviation: 422 for bad JSON. *)
  let malformed = Request_error.Malformed_body "unexpected end of input" in
  assert_equal 400 (status Error_policy.respond_request_error malformed);
  assert_equal 422 (status Realworld_http.respond_request_error malformed)

let suite =
  "structured error model"
  >::: [
         "status policy is shared" >:: test_status_policy_is_shared;
         "connect failure is unavailable" >:: test_connect_failure_is_unavailable;
         "query cancellation is timeout" >:: test_query_cancellation_is_timeout;
         "unique constraint is preserved" >:: test_unique_violation_preserves_constraint;
         "unknown failure is unexpected" >:: test_unknown_database_failure_is_unexpected;
         "invalid stored value is structured and redacted"
         >:: test_invalid_stored_value_is_structured_and_redacted;
         "generic HTTP status and redaction" >:: test_generic_http_status_and_redaction;
         "RealWorld HTTP status and redaction"
         >:: test_realworld_http_status_and_redaction;
       ]

let () = run_test_tt_main suite

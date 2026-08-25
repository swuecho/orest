open OUnit2

let name_of_yojson = function
  | `Assoc fields ->
      (match List.assoc_opt "name" fields with
       | Some (`String name) -> Ok name
       | _ -> Error "name must be a string")
  | _ -> Error "expected an object"

let validate_name name =
  let name = String.trim name in
  if name = "" then Validation.invalid "name" "can't be blank"
  else Validation.valid name

let run body =
  Dream.request ~headers:[ "Content-Type", "application/json" ] body
  |> Realworld_handler.decode_and_validate_body name_of_yojson validate_name
  |> Lwt_main.run

let test_malformed_json _ =
  match run "{" with
  | Error (App_error.Invalid_request _) -> ()
  | _ -> assert_failure "expected malformed JSON to produce Invalid_request"

let test_invalid_input _ =
  match run {|{"name":"   "}|} with
  | Error (App_error.Invalid_input errors) ->
      assert_equal
        [ { Validation.field = "name"; message = "can't be blank" } ]
        errors
  | _ -> assert_failure "expected a blank name to produce Invalid_input"

let test_valid_input _ =
  assert_equal (Ok "Alice") (run {|{"name":" Alice "}|})

let test_unsupported_media_type _ =
  let request = Dream.request ~headers:[ "Content-Type", "text/plain" ] "{}" in
  match Http.decode_body name_of_yojson request |> Lwt_main.run with
  | Error App_error.Unsupported_media_type -> ()
  | _ -> assert_failure "expected Unsupported_media_type"

let test_payload_too_large _ =
  let request =
    Dream.request ~headers:[ "Content-Type", "application/json" ] {|{"name":"x"}|}
  in
  match Http.decode_body ~max_bytes:4 name_of_yojson request |> Lwt_main.run with
  | Error App_error.Payload_too_large -> ()
  | _ -> assert_failure "expected Payload_too_large"

let suite =
  "endpoint"
  >::: [ "malformed JSON" >:: test_malformed_json;
         "invalid input" >:: test_invalid_input;
         "valid input" >:: test_valid_input;
         "unsupported media type" >:: test_unsupported_media_type;
         "payload too large" >:: test_payload_too_large
       ]

let () = run_test_tt_main suite

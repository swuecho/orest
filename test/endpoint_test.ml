open OUnit2

let name_of_yojson = function
  | `Assoc fields -> (
      match List.assoc_opt "name" fields with
      | Some (`String name) -> Ok name
      | _ -> Error "name must be a string")
  | _ -> Error "expected an object"

let validate_name name =
  let name = String.trim name in
  if name = "" then Validation.invalid "name" "can't be blank"
  else Validation.valid name

type test_error = Request of Request_error.t | Application of App_error.t

let run body =
  let open Lwt_result.Syntax in
  let operation =
    let* decoded =
      Dream.request ~headers:[ ("Content-Type", "application/json") ] body
      |> Http.decode_body name_of_yojson
      |> Lwt.map (Result.map_error (fun error -> Request error))
    in
    validate_name decoded
    |> Result.map_error (fun errors -> Application (App_error.invalid_input errors))
    |> Lwt.return
  in
  Lwt_main.run operation

let test_malformed_json _ =
  match run "{" with
  | Error (Request (Request_error.Malformed_body _)) -> ()
  | _ -> assert_failure "expected malformed JSON to produce Malformed_body"

let test_invalid_input _ =
  match run {|{"name":"   "}|} with
  | Error (Application (App_error.Invalid_input errors)) ->
      assert_equal [ { Validation.field = "name"; message = "can't be blank" } ] errors
  | _ -> assert_failure "expected a blank name to produce Invalid_input"

let test_valid_input _ = assert_equal (Ok "Alice") (run {|{"name":" Alice "}|})

let test_unsupported_media_type _ =
  let request = Dream.request ~headers:[ ("Content-Type", "text/plain") ] "{}" in
  match Http.decode_body name_of_yojson request |> Lwt_main.run with
  | Error Request_error.Unsupported_media_type -> ()
  | _ -> assert_failure "expected Unsupported_media_type"

let test_payload_too_large _ =
  let request =
    Dream.request ~headers:[ ("Content-Type", "application/json") ] {|{"name":"x"}|}
  in
  match Http.decode_body ~max_bytes:4 name_of_yojson request |> Lwt_main.run with
  | Error Request_error.Payload_too_large -> ()
  | _ -> assert_failure "expected Payload_too_large"

let test_missing_token _ =
  let request = Dream.request "" in
  let authenticate _ = assert_failure "authentication should not run" in
  assert_equal (Error App_error.Missing_token)
    (Realworld_http.required_user authenticate request |> Lwt_main.run);
  let response =
    Realworld_http.respond_error request App_error.Missing_token |> Lwt_main.run
  in
  assert_equal 401 (Dream.status response |> Dream.status_to_int);
  assert_equal
    (`Assoc [ ("errors", `Assoc [ ("token", `List [ `String "is missing" ]) ]) ])
    (Dream.body response |> Lwt_main.run |> Yojson.Safe.from_string)

let suite =
  "endpoint"
  >::: [
         "malformed JSON" >:: test_malformed_json;
         "invalid input" >:: test_invalid_input;
         "valid input" >:: test_valid_input;
         "unsupported media type" >:: test_unsupported_media_type;
         "payload too large" >:: test_payload_too_large;
         "missing token" >:: test_missing_token;
       ]

let () = run_test_tt_main suite

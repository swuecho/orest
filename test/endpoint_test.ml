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
    (Realworld_auth.resolve (Realworld_auth.required authenticate) request
    |> Lwt_main.run);
  let response =
    Realworld_http.respond_error request App_error.Missing_token |> Lwt_main.run
  in
  assert_equal 401 (Dream.status response |> Dream.status_to_int);
  assert_equal
    (`Assoc [ ("errors", `Assoc [ ("token", `List [ `String "is missing" ]) ]) ])
    (Dream.body response |> Lwt_main.run |> Yojson.Safe.from_string)

let authenticated_user =
  Realworld_user.
    {
      id = User_id.of_int64 42L;
      email = Email.parse "alice@example.com" |> Result.get_ok;
      username = Username.parse "alice" |> Result.get_ok;
      bio = None;
      image = None;
    }

let authenticate encoded =
  if String.equal encoded "valid-token" then Lwt_result.return authenticated_user
  else Lwt_result.fail App_error.Unauthorized

let authenticated_request encoded =
  Dream.request ~headers:[ ("Authorization", "Token " ^ encoded) ] ""

let test_typed_authentication_contexts _ =
  let resolve policy request = Realworld_auth.resolve policy request |> Lwt_main.run in
  assert_equal (Ok ()) (resolve Realworld_auth.public (Dream.request ""));
  assert_equal (Ok None)
    (resolve (Realworld_auth.optional authenticate) (Dream.request ""));
  (match
     resolve
       (Realworld_auth.optional authenticate)
       (authenticated_request "valid-token")
   with
  | Ok (Some context) ->
      assert_equal (User_id.of_int64 42L) (Realworld_auth.user_id context);
      assert_equal "valid-token" (Realworld_auth.encoded_token context)
  | _ -> assert_failure "expected a valid optional authentication context");
  assert_equal (Error App_error.Unauthorized)
    (resolve
       (Realworld_auth.optional authenticate)
       (authenticated_request "invalid-token"));
  assert_equal (Error App_error.Missing_token)
    (resolve (Realworld_auth.required authenticate) (Dream.request ""));
  match
    resolve (Realworld_auth.required authenticate) (authenticated_request "valid-token")
  with
  | Ok context ->
      assert_equal authenticated_user (Realworld_auth.user context);
      assert_equal "valid-token" (Realworld_auth.encoded_token context)
  | Error _ -> assert_failure "expected a required authentication context"

let test_typed_endpoint_derives_security _ =
  let response =
    Endpoint.json_response ~description:"test" ~schema:(`Assoc []) (fun () -> `Null)
  in
  let endpoint =
    Endpoint.get_json_with_auth ~auth:(Realworld_auth.required authenticate)
      ~summary:"test" ~operation_id:"typedAuthTest" ~response "/test"
      (fun _authenticated _request -> Lwt_result.return ())
  in
  assert_equal Api_contract.Required_token (Endpoint.contract endpoint).security

let test_typed_authentication_precedes_body_error _ =
  let authentication_called = ref false in
  let authenticate _encoded =
    authentication_called := true;
    Lwt_result.fail App_error.Unauthorized
  in
  let body =
    Endpoint.validated_json_body ~schema:(`Assoc []) ~validate:validate_name
      name_of_yojson
  in
  let response =
    Endpoint.json_response ~description:"test" ~schema:(`Assoc []) (fun _ -> `Null)
  in
  let request =
    Dream.request
      ~headers:
        [
          ("Authorization", "Token invalid-token"); ("Content-Type", "application/json");
        ]
      "{"
  in
  let rendered =
    Endpoint.with_json_body_and_auth
      (Realworld_auth.required authenticate)
      body response
      (fun _authenticated _name _request -> Lwt_result.return ())
      request
    |> Lwt_main.run
  in
  assert_equal 401 (Dream.status rendered |> Dream.status_to_int);
  assert_bool "authentication must run before body decoding" !authentication_called

let suite =
  "endpoint"
  >::: [
         "malformed JSON" >:: test_malformed_json;
         "invalid input" >:: test_invalid_input;
         "valid input" >:: test_valid_input;
         "unsupported media type" >:: test_unsupported_media_type;
         "payload too large" >:: test_payload_too_large;
         "missing token" >:: test_missing_token;
         "typed authentication contexts" >:: test_typed_authentication_contexts;
         "typed endpoint derives security" >:: test_typed_endpoint_derives_security;
         "typed authentication precedes body error"
         >:: test_typed_authentication_precedes_body_error;
       ]

let () = run_test_tt_main suite

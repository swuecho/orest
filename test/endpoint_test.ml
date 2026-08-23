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
  Dream.request body
  |> Realworld_endpoint.decode_and_validate_body name_of_yojson validate_name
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

let suite =
  "endpoint"
  >::: [ "malformed JSON" >:: test_malformed_json;
         "invalid input" >:: test_invalid_input;
         "valid input" >:: test_valid_input
       ]

let () = run_test_tt_main suite

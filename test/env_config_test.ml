open OUnit2

let lookup values name = List.assoc_opt name values

type settings = { port : int; verbose : bool; name : string }

let specification =
  let open Env_config.Syntax in
  let+ port = Env_config.variable "PORT" ~default:"8080" Env_config.Parse.port
  and+ verbose = Env_config.variable "VERBOSE" ~default:"false" Env_config.Parse.bool
  and+ name = Env_config.required "NAME" Result.ok in
  { port; verbose; name }

let test_defaults_and_values _ =
  match
    Env_config.load specification (lookup [ ("NAME", "svc"); ("VERBOSE", "Yes") ])
  with
  | Ok settings ->
      assert_equal 8080 settings.port;
      assert_equal true settings.verbose;
      assert_equal "svc" settings.name
  | Error _ -> assert_failure "expected valid settings"

let test_reports_every_error_in_order _ =
  match
    Env_config.load specification (lookup [ ("PORT", "0"); ("VERBOSE", "maybe") ])
  with
  | Ok _ -> assert_failure "expected errors"
  | Error errors ->
      assert_equal ~printer:(String.concat "; ")
        [
          "PORT must be an integer between 1 and 65535";
          "VERBOSE must be true or false";
          "NAME is required";
        ]
        (List.map Env_config.error_message errors)

let test_invalid_default_is_reported _ =
  let specification =
    Env_config.variable "LIMIT" ~default:"none" Env_config.Parse.positive_int
  in
  match Env_config.load specification (lookup []) with
  | Error [ { variable = "LIMIT"; message = "must be a positive integer" } ] -> ()
  | _ -> assert_failure "expected the default to be parsed"

let () =
  run_test_tt_main
    ("env config"
    >::: [
           "defaults and values" >:: test_defaults_and_values;
           "reports every error in order" >:: test_reports_every_error_in_order;
           "invalid default is reported" >:: test_invalid_default_is_reported;
         ])

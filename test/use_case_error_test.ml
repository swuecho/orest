open Todo_backend_ports
open OUnit2

let dependency_failure =
  App_error.infrastructure_failure ~component:"test" ~operation:"repository.get"
    ~kind:App_error.Unavailable ~diagnostic:"not exposed to clients"

let test_dependency_is_explicit _ =
  match Use_case_error.of_dependency dependency_failure with
  | Use_case_error.Dependency_failure error -> assert_equal dependency_failure error
  | _ -> assert_failure "expected an application dependency failure"

let test_required_value _ =
  match
    Use_case_error.required ~resource:"article" (Lwt_result.return None)
    |> Lwt_main.run
  with
  | Error (Use_case_error.Not_found "article") -> ()
  | _ -> assert_failure "expected an application not-found error"

let () =
  run_test_tt_main
    ("use-case errors"
    >::: [
           "dependency failures are explicit" >:: test_dependency_is_explicit;
           "required values use application errors" >:: test_required_value;
         ])

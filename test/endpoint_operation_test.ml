let run = Lwt_main.run

let () =
  let open Realworld_endpoint.Operation.Syntax in
  let successful =
    let* first = Realworld_endpoint.Operation.return 2 in
    let* second = Realworld_endpoint.Operation.return 3 in
    Realworld_endpoint.Operation.return (first * second)
  in
  assert (run successful = Ok 6)

let () =
  let open Realworld_endpoint.Operation.Syntax in
  let continued = ref false in
  let failed =
    let* _ =
      Realworld_endpoint.Operation.of_result
        (Error App_error.Invalid_credentials)
    in
    continued := true;
    Realworld_endpoint.Operation.return ()
  in
  assert (run failed = Error App_error.Invalid_credentials);
  assert (not !continued)

let () =
  let errors =
    [ { Validation.field = "email"; message = "is invalid" } ]
  in
  match run (Realworld_endpoint.Operation.of_validation (Error errors)) with
  | Error (App_error.Invalid_input actual) -> assert (actual = errors)
  | _ -> assert false

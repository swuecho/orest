open OUnit2
open Todo_backend_ports

let run computation = Lwt_main.run computation

let return_and_map _context =
  App_effect.return 20 |> App_effect.map (( + ) 22) |> run |> assert_equal (Ok 42)

let bind_short_circuits _context =
  let continued = ref false in
  let computation =
    App_effect.bind (App_effect.fail App_error.Unauthorized) (fun () ->
        continued := true;
        App_effect.return ())
  in
  assert_equal (Error App_error.Unauthorized) (run computation);
  assert_equal false !continued

let syntax_composes _context =
  let open App_effect.Syntax in
  let computation =
    let* left = App_effect.return 20 in
    let+ right = App_effect.return 22 in
    left + right
  in
  assert_equal (Ok 42) (run computation)

let () =
  run_test_tt_main
    ("app_effect"
    >::: [
           "return and map" >:: return_and_map;
           "bind short-circuits" >:: bind_short_circuits;
           "syntax composes" >:: syntax_composes;
         ])

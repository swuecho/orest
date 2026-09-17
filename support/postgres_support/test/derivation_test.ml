open OUnit2

type row = {
  raw_id : int;
  raw_name : string;
  raw_note : string option;
  raw_tags : string list;
}

type decoded = { id : int; name : string; note : string option; tags : string list }

let calls = ref []

let parse value =
  calls := !calls @ [ value ];
  if value = "" then Error "must not be empty" else Ok (String.uppercase_ascii value)

let decode ~operation row =
  [%stored_row
    operation
      {
        id = row.raw_id;
        name = row.raw_name [@stored.parse parse];
        note = row.raw_note [@stored.optional parse];
        tags = row.raw_tags [@stored.list parse];
      }]

let test_mapping _ =
  calls := [];
  assert_equal
    (Ok (7, "ADA", None, [ "ONE"; "TWO" ]))
    (decode ~operation:"ReadUser"
       { raw_id = 7; raw_name = "Ada"; raw_note = None; raw_tags = [ "one"; "two" ] }
    |> Result.map (fun value -> (value.id, value.name, value.note, value.tags)));
  assert_equal [ "Ada"; "one"; "two" ] !calls;
  calls := [];
  (match
     decode ~operation:"ReadUser"
       { raw_id = 7; raw_name = ""; raw_note = Some "later"; raw_tags = [] }
   with
  | Error (App_error.Infrastructure_failure failure) ->
      assert_equal "ReadUser" failure.operation;
      assert_equal "postgresql" failure.component;
      assert_equal "invalid stored value for name: must not be empty" failure.diagnostic
  | _ -> assert_failure "expected a stored-value failure");
  assert_equal [ "" ] !calls

let () =
  run_test_tt_main ("row derivation" >::: [ "mapping and failure" >:: test_mapping ])

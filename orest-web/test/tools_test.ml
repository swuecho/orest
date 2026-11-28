(* The contract tools' command line, run in-process over a two-operation contract: every
   command is dispatched through [Cli.run], and the result is the exit status a Makefile
   or a CI step would see. *)

open OUnit2

let operation ?(summary_explicit = false) ~meth ~path ~operation_id ~tags ~summary () :
    Api_contract.operation =
  {
    meth;
    path;
    tags;
    summary;
    summary_explicit;
    description = None;
    operation_id;
    deprecated = false;
    parameters = [];
    request_body = None;
    responses =
      [
        {
          Api_contract.status = "200";
          description = "";
          schema = Some (`Assoc [ ("type", `String "object") ]);
          media_types = Api_contract.json_media_types;
          headers = [];
        };
      ];
    security = Api_contract.No_security;
  }

let items =
  [
    operation ~meth:`POST ~path:"/items" ~operation_id:"createItem" ~tags:[ "Items" ]
      ~summary:"Create an item" ();
    operation ~meth:`GET ~path:"/items" ~operation_id:"listItems" ~tags:[ "Items" ]
      ~summary:"List the items" ();
  ]

let run ?(contracts = items) ?module_layers ~root arguments =
  Orest_web_tools.Cli.run
    ~argv:(Array.of_list ("tool" :: arguments))
    ~source_root:root ?module_layers ~title:"Items"
    ~contracts:(fun () -> contracts)
    ()

let with_directory test context =
  let directory = bracket_tmpdir context in
  test directory (Filename.concat directory "golden.md")

let read path = In_channel.with_open_bin path In_channel.input_all
let write path text = Out_channel.with_open_bin path (fun c -> output_string c text)

let test_unknown_command_is_a_usage_error =
  with_directory (fun root _ ->
      assert_equal ~printer:string_of_int 2 (run ~root [ "nope" ]);
      assert_equal ~printer:string_of_int 2 (run ~root []);
      assert_equal ~printer:string_of_int 2 (run ~root [ "routes"; "--nope" ]))

(* A golden is written by [--update], accepted by [--check] while it is current, and
   rejected once the file or the contract moves. *)
let test_golden_round_trip command =
  with_directory (fun root golden ->
      assert_equal ~printer:string_of_int 1 (run ~root [ command; "--check"; golden ]);
      assert_equal ~printer:string_of_int 0 (run ~root [ command; "--update"; golden ]);
      assert_equal ~printer:string_of_int 0 (run ~root [ command; "--check"; golden ]);
      write golden (read golden ^ "edited\n");
      assert_equal ~printer:string_of_int 1 (run ~root [ command; "--check"; golden ]))

let test_route_index_follows_the_contract =
  with_directory (fun root golden ->
      assert_equal 0 (run ~root [ "routes"; "--update"; golden ]);
      let index = read golden in
      let position needle =
        match Orest_web_tools.Files.find_substring_from index needle 0 with
        | Some position -> position
        | None -> assert_failure (needle ^ " is not in the index")
      in
      assert_bool "GET sorts before POST on the same path"
        (position "listItems" < position "createItem");
      assert_equal ~printer:string_of_int 1
        (run ~contracts:(List.tl items) ~root [ "routes"; "--check"; golden ]))

let test_contract_baseline =
  with_directory (fun root _ ->
      let baseline = Filename.concat root "baseline.json" in
      let contract ?contracts arguments =
        run ?contracts ~root ([ "contract"; "--baseline"; baseline ] @ arguments)
      in
      assert_equal ~printer:string_of_int 2 (contract []);
      assert_equal ~printer:string_of_int 0 (contract [ "--update" ]);
      assert_equal ~printer:string_of_int 0 (contract []);
      (* Removing an operation breaks a client that calls it. *)
      assert_equal ~printer:string_of_int 1 (contract ~contracts:(List.tl items) []))

(* [check] and [update] cover the baseline and the three indices in one run. *)
let test_check_and_update_cover_every_committed_file =
  with_directory (fun root _ ->
      let committed command = run ~root [ command; "--dir"; root ] in
      assert_equal ~printer:string_of_int 2 (committed "check");
      assert_equal ~printer:string_of_int 0 (committed "update");
      List.iter
        (fun name -> assert_bool name (Sys.file_exists (Filename.concat root name)))
        [ "baseline.json"; "routes.md"; "schemas.md"; "errors.md" ];
      assert_equal ~printer:string_of_int 0 (committed "check");
      let errors = Filename.concat root "errors.md" in
      write errors (read errors ^ "edited\n");
      assert_equal ~printer:string_of_int 1 (committed "check"))

let test_openapi_export =
  with_directory (fun root _ ->
      let output = Filename.concat root "openapi.json" in
      assert_equal 0
        (run ~root [ "openapi"; "--output"; output; "--server-url"; "http://api.test" ]);
      let document = Yojson.Safe.from_string (read output) in
      assert_equal []
        (Orest_web_testing.Openapi_assert.errors document)
        ~printer:(String.concat "\n");
      assert_equal
        (`List [ `Assoc [ ("url", `String "http://api.test") ] ])
        (Yojson.Safe.Util.member "servers" document))

let test_conventions =
  with_directory (fun root _ ->
      assert_equal ~printer:string_of_int 0 (run ~root [ "conventions" ]);
      let untagged =
        operation ~meth:`GET ~path:"/other" ~operation_id:"Get_other" ~tags:[]
          ~summary:"" ()
      in
      assert_equal ~printer:string_of_int 1
        (run ~contracts:[ untagged ] ~root [ "conventions" ]);
      let redundant =
        operation ~summary_explicit:true ~meth:`GET ~path:"/items"
          ~operation_id:"listItems" ~tags:[ "Items" ] ~summary:"List items" ()
      in
      assert_equal ~printer:string_of_int 1
        (run ~contracts:[ redundant ] ~root [ "conventions" ]);
      (* A module is placed by its suffix. *)
      write (Filename.concat root "item_controller.ml") "";
      let module_layers = [ ("controller", Filename.concat root "web") ] in
      assert_equal ~printer:string_of_int 1 (run ~module_layers ~root [ "conventions" ]))

let suite =
  "contract tools"
  >::: [
         "unknown command" >:: test_unknown_command_is_a_usage_error;
         "routes golden" >:: test_golden_round_trip "routes";
         "schemas golden" >:: test_golden_round_trip "schemas";
         "errors golden" >:: test_golden_round_trip "errors";
         "route index follows the contract" >:: test_route_index_follows_the_contract;
         "contract baseline" >:: test_contract_baseline;
         "check and update" >:: test_check_and_update_cover_every_committed_file;
         "openapi export" >:: test_openapi_export;
         "conventions" >:: test_conventions;
       ]

let () = run_test_tt_main suite

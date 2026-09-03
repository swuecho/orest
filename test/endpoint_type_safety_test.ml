open OUnit2

let rec find_build_root directory remaining =
  let marker = Filename.concat directory "lib/web" in
  if Sys.file_exists marker then directory
  else if remaining = 0 then
    assert_failure "could not locate the Dune build root for compile-failure tests"
  else
    let parent = Filename.dirname directory in
    if String.equal parent directory then assert_failure "reached filesystem root"
    else find_build_root parent (remaining - 1)

let read_all channel =
  let buffer = Buffer.create 512 in
  (try
     while true do
       Buffer.add_string buffer (input_line channel);
       Buffer.add_char buffer '\n'
     done
   with End_of_file -> ());
  Buffer.contents buffer

let compiler_command build source =
  let include_directory relative =
    " -I " ^ Filename.quote (Filename.concat build relative)
  in
  String.concat ""
    [
      "ocamlfind ocamlc -c -package dream,lwt.unix,yojson";
      include_directory "lib/domain/.todo_backend_domain.objs/byte";
      include_directory "lib/ports/.todo_backend_ports.objs/byte";
      include_directory "lib/application/.todo_backend_application.objs/byte";
      include_directory "lib/web/framework/.orest_web.objs/byte";
      include_directory "support/app_kernel/.app_kernel.objs/byte";
      include_directory "support/api_contract/.api_contract.objs/byte";
      include_directory "support/validation/.validation_support.objs/byte";
      " -open Orest_web -open Todo_backend_domain -open Todo_backend_ports";
      " -open Todo_backend_application ";
      Filename.quote source;
      " 2>&1";
    ]

let rejects name source expected_fragment =
  let build = find_build_root (Filename.dirname Sys.executable_name) 8 in
  let filename = Filename.temp_file ("endpoint_" ^ name) ".ml" in
  let output = open_out filename in
  output_string output source;
  close_out output;
  let channel = Unix.open_process_in (compiler_command build filename) in
  let diagnostic = read_all channel in
  let status = Unix.close_process_in channel in
  Sys.remove filename;
  match status with
  | Unix.WEXITED 0 -> assert_failure (name ^ " unexpectedly compiled")
  | _ ->
      assert_bool
        (Printf.sprintf "%s produced an unexpected diagnostic:\n%s" name diagnostic)
        (String.contains diagnostic expected_fragment.[0]
        &&
        let pattern = Str.regexp_string expected_fragment in
        try
          ignore (Str.search_forward pattern diagnostic 0);
          true
        with Not_found -> false)

let prelude =
  {|
let response =
  Endpoint.json_response ~description:"test"
    (Api_codec.Response.make ~schema:(`Assoc [])
      ~encode:(fun (_ : string) -> `String "test"))

let request = Request_decoder.succeed ()
|}

let test_json_rejects_no_content _ =
  rejects "json_no_content"
    (prelude
   ^ {|
let bad =
  Endpoint.json_response ~status:`No_Content ~description:"bad"
    (Api_codec.Response.make ~schema:(`Assoc []) ~encode:(fun () -> `Null))
|}
    )
    "No_Content"

let test_typed_get_rejects_security_override _ =
  rejects "typed_security_override"
    (prelude
   ^ {|
let bad =
  Endpoint.Json.get ~security:Endpoint.Required_token
    ~auth:Authentication.public ~request ~summary:"bad" ~operation_id:"bad"
    ~response Route.root (fun _context -> Lwt_result.return "bad")
|}
    )
    "security"

let test_typed_get_rejects_manual_parameters _ =
  rejects "typed_manual_parameters"
    (prelude
   ^ {|
let bad =
  Endpoint.Json.get ~parameters:[] ~auth:Authentication.public ~request
    ~summary:"bad" ~operation_id:"bad" ~response Route.root
    (fun _context -> Lwt_result.return "bad")
|}
    )
    "parameters"

let test_old_builder_is_not_exposed _ =
  rejects "old_builder"
    (prelude ^ {|let bad = Endpoint.Json.get_with_auth|})
    "get_with_auth"

let test_existential_request_must_match_handler _ =
  rejects "existential_request_mismatch"
    {|
let decoder = Request_decoder.succeed 42L
let response =
  Endpoint.json_response ~description:"test"
    (Api_codec.Response.make ~schema:(`Assoc [])
      ~encode:(fun (_ : string) -> `String "test"))

let handler (_context : (unit, string, unit) Handler_context.t) =
  Lwt_result.return "ok"

let bad =
  Endpoint.Json.get ~auth:Authentication.public ~request:decoder ~summary:"bad"
    ~operation_id:"bad" ~response Route.root handler
|}
    "string"

let suite =
  "endpoint-type-safety"
  >::: [
         "JSON rejects 204 status" >:: test_json_rejects_no_content;
         "typed endpoint rejects security override"
         >:: test_typed_get_rejects_security_override;
         "typed endpoint rejects manual parameters"
         >:: test_typed_get_rejects_manual_parameters;
         "old builder matrix is hidden" >:: test_old_builder_is_not_exposed;
         "existential request matches handler"
         >:: test_existential_request_must_match_handler;
       ]

let () = run_test_tt_main suite

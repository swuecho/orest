open OUnit2

let rec find_project_root directory remaining =
  let marker = Filename.concat directory "_build/default/lib/web" in
  if Sys.file_exists marker then directory
  else if remaining = 0 then
    assert_failure "could not locate the Dune build root for compile-failure tests"
  else
    let parent = Filename.dirname directory in
    if String.equal parent directory then assert_failure "reached filesystem root"
    else find_project_root parent (remaining - 1)

let read_all channel =
  let buffer = Buffer.create 512 in
  (try
     while true do
       Buffer.add_string buffer (input_line channel);
       Buffer.add_char buffer '\n'
     done
   with End_of_file -> ());
  Buffer.contents buffer

let compiler_command project_root source =
  let build = Filename.concat project_root "_build/default" in
  let include_directory relative =
    " -I " ^ Filename.quote (Filename.concat build relative)
  in
  String.concat ""
    [
      "ocamlfind ocamlc -c -package dream,lwt.unix,yojson";
      include_directory "lib/domain/.todo_backend_domain.objs/byte";
      include_directory "lib/ports/.todo_backend_ports.objs/byte";
      include_directory "lib/application/.todo_backend_application.objs/byte";
      include_directory "lib/web/.todo_backend_web.objs/byte";
      include_directory "support/api_contract/.api_contract.objs/byte";
      include_directory "support/validation/.validation_support.objs/byte";
      " -open Todo_backend_domain -open Todo_backend_ports";
      " -open Todo_backend_application -open Todo_backend_web ";
      Filename.quote source;
      " 2>&1";
    ]

let rejects name source expected_fragment =
  let project_root = find_project_root (Sys.getcwd ()) 8 in
  let filename = Filename.temp_file ("endpoint_" ^ name) ".ml" in
  let output = open_out filename in
  output_string output source;
  close_out output;
  let channel = Unix.open_process_in (compiler_command project_root filename) in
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
open Endpoint.Internal

let response =
  Endpoint.json_response ~description:"test" ~schema:(`Assoc [])
    (fun (_ : string) -> `String "test")

let request = Request_decoder.succeed ()
|}

let test_get_with_body _ =
  rejects "get_with_body"
    (prelude
   ^ {|
let bad body handler =
  {
    meth = Get_method;
    authentication = Unchecked Endpoint.No_security;
    operation = With_body (request, body, handler);
    representation = Json_output response;
  }
|}
    )
    "has_body"

let test_json_with_empty_output _ =
  rejects "json_with_empty_output"
    (prelude
   ^ {|
let bad handler =
  {
    meth = Post_method;
    authentication = Unchecked Endpoint.No_security;
    operation = Without_body (request, handler);
    representation = Empty_output;
  }
|}
    )
    "empty_output"

let test_required_auth_with_optional_handler _ =
  rejects "required_auth_with_optional_handler"
    (prelude
   ^ {|
let bad
    (auth : Realworld_auth.authenticated Realworld_auth.policy)
    (handler :
      Realworld_auth.authenticated option ->
      unit ->
      Dream.request ->
      string Endpoint.result_lwt) =
  {
    meth = Get_method;
    authentication = Authenticated auth;
    operation = Without_body (request, handler);
    representation = Json_output response;
  }
|}
    )
    "authenticated option"

let test_no_content_returning_resource _ =
  rejects "no_content_returning_resource"
    {|
open Endpoint.Internal

let bad
    (handler : unit -> unit -> Dream.request -> string Endpoint.result_lwt) =
  Without_body_no_content (Request_decoder.succeed (), handler)
|}
    "string"

let test_existential_request_must_match_handler _ =
  rejects "existential_request_mismatch"
    {|
open Endpoint.Internal

let decoder = Request_decoder.succeed 42L

let handler
    (_context : unit)
    (_decoded : string)
    (_request : Dream.request) =
  Lwt_result.return "ok"

let bad = Without_body (decoder, handler)
|}
    "string"

let suite =
  "endpoint-type-safety"
  >::: [
         "GET rejects a body" >:: test_get_with_body;
         "JSON rejects an empty representation" >:: test_json_with_empty_output;
         "required auth rejects optional handler"
         >:: test_required_auth_with_optional_handler;
         "no-content rejects a resource" >:: test_no_content_returning_resource;
         "existential request matches handler"
         >:: test_existential_request_must_match_handler;
       ]

let () = run_test_tt_main suite

open OUnit2

(* The build root is the directory holding the framework's compiled interfaces. The
   marker is the framework's own, so the search succeeds when only the orest-web package
   is built (as opam does), without the application's directories. *)
let rec find_build_root directory remaining =
  let marker = Filename.concat directory "orest-web/.orest_web.objs/byte" in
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
      include_directory "orest-web/.orest_web.objs/byte";
      include_directory "support/app_kernel/.app_kernel.objs/byte";
      include_directory "support/openapi/.openapi.objs/byte";
      include_directory "support/validation/.validation_support.objs/byte";
      include_directory "support/env_config/.env_config.objs/byte";
      " -open Orest_web ";
      Filename.quote source;
      " 2>&1";
    ]

let compile name source =
  let build = find_build_root (Filename.dirname Sys.executable_name) 8 in
  let filename = Filename.temp_file ("endpoint_" ^ name) ".ml" in
  let output = open_out filename in
  output_string output source;
  close_out output;
  let channel = Unix.open_process_in (compiler_command build filename) in
  let diagnostic = read_all channel in
  let status = Unix.close_process_in channel in
  Sys.remove filename;
  (status, diagnostic)

let accepts name source =
  match compile name source with
  | Unix.WEXITED 0, _ -> ()
  | _, diagnostic -> assert_failure (name ^ " did not compile:\n" ^ diagnostic)

let rejects name source expected_fragment =
  let status, diagnostic = compile name source in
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

(* The snippets compile except for the one mistake each names, so a rejection is for
   that mistake and not for an unrelated error in the scaffolding. *)
let prelude =
  {|
let response =
  Response.json ~description:"test"
    (Api_codec.Response.make ~schema:(`Assoc [])
      ~encode:(fun (_ : string) -> `String "test")
      ~decode:(fun _ -> Ok "test"))
|}

let test_prelude_compiles _ =
  accepts "prelude"
    (prelude
   ^ {|
let good =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~security:Authentication.Security.public ~operation_id:"good" ~response
       Route.root)
    (fun () -> Lwt_result.return "good")
|}
    )

let test_implement_rejects_security_override _ =
  rejects "implement_security_override"
    (prelude
   ^ {|
let bad =
  Endpoint.implement ~security:() ~auth:Authentication.public
    (Spec.get ~security:Authentication.Security.public ~operation_id:"bad" ~response
       Route.root)
    (fun () -> Lwt_result.return "bad")
|}
    )
    "security"

let test_spec_rejects_manual_parameters _ =
  rejects "spec_manual_parameters"
    (prelude
   ^ {|
let bad =
  Spec.get ~parameters:[] ~security:Authentication.Security.public ~operation_id:"bad"
    ~response Route.root
|}
    )
    "parameters"

let test_method_builders_are_gone _ =
  rejects "method_builder" (prelude ^ {|let bad = Endpoint.get|}) "get"

let test_query_input_must_match_handler _ =
  rejects "query_input_mismatch"
    (prelude
   ^ {|
let decoder = Request_decoder.required_query ~name:"n" Scalar_codec.int64

let handler (_params : string) (_actor : unit) = Lwt_result.return "ok"

let bad =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~security:Authentication.Security.public ~operation_id:"bad" ~response
       Route.(root /? decoder))
    handler
|}
    )
    "string"

let test_get_rejects_trailing_body_argument _ =
  rejects "get_trailing_body"
    (prelude
   ^ {|
let bad =
  Endpoint.implement ~auth:Authentication.public
    (Spec.get ~security:Authentication.Security.public ~operation_id:"bad" ~response
       Route.root)
    (fun () () -> Lwt_result.return "bad")
|}
    )
    "too many arguments"

let suite =
  "endpoint-type-safety"
  >::: [
         "the snippets' scaffolding compiles" >:: test_prelude_compiles;
         "implement rejects a security override"
         >:: test_implement_rejects_security_override;
         "spec rejects manual parameters" >:: test_spec_rejects_manual_parameters;
         "method builders are gone" >:: test_method_builders_are_gone;
         "query input matches handler" >:: test_query_input_must_match_handler;
         "get rejects trailing body argument"
         >:: test_get_rejects_trailing_body_argument;
       ]

let () = run_test_tt_main suite

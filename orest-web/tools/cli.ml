type context = {
  title : string;
  contracts : unit -> Api_contract.operation list;
  source_root : string;
  module_layers : (string * string) list;
  regenerate : string option;
}

let with_options = Command.with_options ?anonymous:None

let source_options context =
  let source = ref false in
  let root = ref context.source_root in
  ( [
      ("--source", Arg.Set source, "Include a Source (file:line) column");
      ( "--root",
        Arg.Set_string root,
        Printf.sprintf "Source tree to scan for declarations (default: %s)"
          context.source_root );
    ],
    source,
    root )

let openapi context arguments =
  let output = ref "openapi.json" in
  let server_url = ref "http://localhost:8080" in
  let options =
    [
      ("--output", Arg.Set_string output, "Output JSON file (default: openapi.json)");
      ( "--server-url",
        Arg.Set_string server_url,
        "Base URL included in the OpenAPI servers array" );
    ]
  in
  with_options "openapi" options arguments (fun () ->
      let document =
        Openapi_document.json ~title:context.title ~servers:[ !server_url ]
          (context.contracts ())
      in
      Files.write_file !output (Yojson.Safe.pretty_to_string document);
      0)

let mock context arguments =
  let port = ref 8080 in
  let interface = ref "127.0.0.1" in
  let options =
    [
      ("--port", Arg.Set_int port, "Port to listen on (default: 8080)");
      ("--interface", Arg.Set_string interface, "Interface to bind (default: 127.0.0.1)");
    ]
  in
  with_options "mock" options arguments (fun () ->
      Mock.serve ~title:context.title ~interface:!interface ~port:!port
        (context.contracts ());
      0)

let contract context arguments =
  let baseline = ref "contract/baseline.json" in
  let update = ref false in
  let options =
    [
      ( "--baseline",
        Arg.Set_string baseline,
        "Contract snapshot to compare against (default: contract/baseline.json)" );
      ("--update", Arg.Set update, "Write the current contract as the baseline and exit");
    ]
  in
  with_options "contract" options arguments (fun () ->
      Contract_check.run ~baseline:!baseline ~update:!update (context.contracts ()))

let routes context arguments =
  let golden_options, target = Golden.options () in
  let source_options, source, root = source_options context in
  with_options "routes" (source_options @ golden_options) arguments (fun () ->
      let operations = context.contracts () in
      let index source () = Route_index.index ~source ~root:!root operations in
      Golden.run ~name:"route index"
        ~summary:(Printf.sprintf "%d operations" (List.length operations))
        ?regenerate:context.regenerate ~committed:(index false) ~shown:(index !source)
        (target ()))

let schemas context arguments =
  let golden_options, target = Golden.options () in
  let source_options, source, root = source_options context in
  with_options "schemas" (source_options @ golden_options) arguments (fun () ->
      let components =
        Schema_index.components ~title:context.title (context.contracts ())
      in
      let index source () = Schema_index.index ~source ~root:!root components in
      Golden.run ~name:"schema index"
        ~summary:(Printf.sprintf "%d components" (List.length components))
        ?regenerate:context.regenerate ~committed:(index false) ~shown:(index !source)
        (target ()))

let errors context arguments =
  let golden_options, target = Golden.options () in
  with_options "errors" golden_options arguments (fun () ->
      match Error_index.index () with
      | Error message ->
          prerr_endline message;
          1
      | Ok (table, codes) ->
          let table () = table in
          Golden.run ~name:"error index"
            ~summary:(Printf.sprintf "%d codes" codes)
            ?regenerate:context.regenerate ~committed:table ~shown:table (target ()))

let conventions context arguments =
  let root = ref context.source_root in
  let options =
    [ ("--root", Arg.Set_string root, "Source tree to scan (default: lib)") ]
  in
  with_options "conventions" options arguments (fun () ->
      let operations = context.contracts () in
      match
        Conventions.problems ~root:!root ~module_layers:context.module_layers operations
      with
      | [] ->
          Printf.printf "endpoint conventions hold (%d operations)\n"
            (List.length operations);
          0
      | problems ->
          List.iter prerr_endline problems;
          Printf.eprintf "%d endpoint convention(s) violated\n" (List.length problems);
          1)

(* The committed copies under one directory, in the order they are checked. *)
let committed context directory flag =
  let file name = Filename.concat directory name in
  [
    (fun () ->
      Contract_check.run ~baseline:(file "baseline.json")
        ~update:(String.equal flag "--update")
        (context.contracts ()));
    (fun () -> routes context [ flag; file "routes.md" ]);
    (fun () -> schemas context [ flag; file "schemas.md" ]);
    (fun () -> errors context [ flag; file "errors.md" ]);
  ]

let directory_option () =
  let directory = ref "contract" in
  ( [
      ( "--dir",
        Arg.Set_string directory,
        "Directory of the committed contract files (default: contract)" );
    ],
    directory )

let check context arguments =
  let options, directory = directory_option () in
  with_options "check" options arguments (fun () ->
      Command.all
        (committed context !directory "--check" @ [ (fun () -> conventions context []) ]))

let update context arguments =
  let options, directory = directory_option () in
  with_options "update" options arguments (fun () ->
      Command.all (committed context !directory "--update"))

let builtin context : Command.t list =
  [
    ( "check",
      "Check the baseline, the three indices, and the conventions in one run",
      check context );
    ("update", "Rewrite the baseline and the three indices", update context);
    ("openapi", "Export the OpenAPI document", openapi context);
    ("mock", "Serve the contract as a mock, without a database", mock context);
    ("contract", "Compare the contract with its committed baseline", contract context);
    ("routes", "Print, check, or update the endpoint index", routes context);
    ("schemas", "Print, check, or update the component schema index", schemas context);
    ("errors", "Print, check, or update the error-code table", errors context);
    ( "conventions",
      "Check operation-id, tag, summary, and module conventions",
      conventions context );
  ]

let run ?argv ?(source_root = "lib") ?(module_layers = []) ?regenerate ?(commands = [])
    ~title ~contracts () =
  let context = { title; contracts; source_root; module_layers; regenerate } in
  Command.dispatch ?argv (builtin context @ commands)

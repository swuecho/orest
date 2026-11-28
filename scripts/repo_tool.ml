(* This repository's own checks and generators, behind one command line: the
   architecture and module maps, source hygiene, the documentation graph, and the
   skeletons for a new DTO or endpoint. None of them links the application, so they run
   whether or not it builds. `make check` runs [check]; `make fix` runs [update]. *)

open Orest_web_tools

let architecture_path = "docs/product/architecture-map.md"
let module_map_path = "docs/product/module-map.md"
let regenerate = "make fix"

let architecture arguments =
  let golden_options, target = Golden.options () in
  let rules = ref false in
  let root = ref "." in
  let options =
    [
      ( "--rules",
        Arg.Set rules,
        "Exit non-zero if a library depends on a forbidden layer" );
      ("--root", Arg.Set_string root, "Source root (default: .)");
    ]
  in
  Command.with_options "architecture" (options @ golden_options) arguments (fun () ->
      if !rules then Architecture_map.rules !root
      else
        let map, entries = Architecture_map.map !root in
        let map () = map in
        Golden.run ~name:"architecture map"
          ~summary:(Printf.sprintf "%d entries" entries)
          ~regenerate ~committed:map ~shown:map (target ()))

let module_map arguments =
  let golden_options, target = Golden.options () in
  Command.with_options "module-map" golden_options arguments (fun () ->
      let map, modules, tests = Module_map.map () in
      let map () = map in
      Golden.run ~name:"module map"
        ~summary:(Printf.sprintf "%d modules, %d test files" modules tests)
        ~regenerate ~explain:Module_map.report_difference ~committed:map ~shown:map
        (target ()))

let no_options name run arguments = Command.with_options name [] arguments run

let scaffold arguments =
  match arguments with
  | [ "dto"; name ] ->
      print_string (Scaffold.dto name);
      0
  | [ "endpoint"; operation_id ] ->
      print_string (Scaffold.endpoint operation_id);
      0
  | _ ->
      prerr_endline "usage: new (dto <Name> | endpoint <operationId>)";
      2

let check =
  no_options "check" (fun () ->
      Command.all
        [
          (fun () -> architecture [ "--check"; architecture_path ]);
          (fun () -> architecture [ "--rules" ]);
          (fun () -> module_map [ "--check"; module_map_path ]);
          Hygiene.check;
          Doc_graph.check;
        ])

let update =
  no_options "update" (fun () ->
      Command.all
        [
          (fun () -> architecture [ "--update"; architecture_path ]);
          (fun () -> module_map [ "--update"; module_map_path ]);
        ])

let () =
  exit
    (Command.dispatch
       [
         ("check", "Check the two maps, the layer rules, hygiene, and the docs", check);
         ("update", "Rewrite the architecture and module maps", update);
         ("architecture", "Print, check, or update the dependency map", architecture);
         ("module-map", "Print, check, or update the module reading map", module_map);
         ( "hygiene",
           "Check for escape hatches and skipped tests",
           no_options "hygiene" Hygiene.check );
         ( "docs",
           "Check documentation links and reachability",
           no_options "docs" Doc_graph.check );
         ("new", "Print a DTO or endpoint skeleton", scaffold);
       ])

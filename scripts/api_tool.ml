(* The application's contract tools: the framework's command line over this API's
   specs. `make openapi`, `routes`, `schemas`, `errors`, `contract-check`, `conventions`,
   and `mock` all run it. *)

let () =
  exit
    (Orest_web_tools.Cli.run ~title:App.api_title ~contracts:App.contracts
       ~regenerate:"make contract-baseline"
       ~module_layers:
         [
           ("controller", "lib/web");
           ("dto", "lib/api");
           ("api", "lib/api");
           ("repository", "lib/infrastructure");
           ("port", "lib/ports");
         ]
       ())

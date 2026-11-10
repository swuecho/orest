(* The application's contract tools: the framework's command line over this API's
   specs. `make openapi`, `routes`, `schemas`, `errors`, `contract-check`, `conventions`,
   `mock`, and `trace` all run it; the trace is this application's own command. *)

let () =
  exit
    (Orest_web_tools.Cli.run ~title:App.api_title ~contracts:App.contracts
       ~regenerate:"make contract-baseline"
       ~commands:[ ("trace", "Print an operation's handler-to-SQL chain", Trace.run) ]
       ~module_layers:
         [
           ("controller", "lib/web");
           ("dto", "lib/api");
           ("api", "lib/api");
           ("repository", "lib/infrastructure");
           ("port", "lib/ports");
         ]
       ())

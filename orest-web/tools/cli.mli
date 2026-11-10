(** One command line for every contract tool.

    An application's tool executable is a single call:

    {[
    let () =
      exit (Orest_web_tools.Cli.run ~title:"My API" ~contracts:My_app.contracts ())
    ]}

    and it then answers [check] and [update], which cover every committed contract file
    in one run, and the single-purpose [openapi], [mock], [contract], [routes],
    [schemas], [errors], and [conventions]. Run it with no command for the list, and
    [<command> --help] for a command's options. *)

val run :
  ?argv:string array ->
  ?source_root:string ->
  ?module_layers:(string * string) list ->
  ?regenerate:string ->
  ?commands:Command.t list ->
  title:string ->
  contracts:(unit -> Api_contract.operation list) ->
  unit ->
  int
(** [run ~title ~contracts ()] runs the command named by [argv] (default [Sys.argv]) and
    returns the process exit status: [0] on success, [1] when a check fails, [2] for a
    usage error. [contracts] is called only by a command that reads the contract.

    [source_root] (default ["lib"]) is the tree scanned for source locations and for the
    source-level conventions. [module_layers] is passed to {!Conventions.problems}.
    [regenerate] is the command a stale index check tells the reader to run, such as
    ["make contract-baseline"]. [commands] are the application's own commands, listed
    and dispatched after the built-in ones. *)

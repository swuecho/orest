(** Endpoint conventions that are not type errors but keep the contract readable: a
    lowerCamelCase operation id, a tag, a summary that says more than the derived one,
    and modules placed by their suffix. *)

val problems :
  root:string ->
  module_layers:(string * string) list ->
  Api_contract.operation list ->
  string list
(** One message per violation; empty when every convention holds. The sources under
    [root] are scanned for redundant summaries and for misplaced modules:
    [module_layers] pairs a module-name suffix, such as ["controller"], with the
    directory its modules belong under. *)

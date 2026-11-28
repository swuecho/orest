(** The endpoint contract as a human-readable Markdown table, one row per operation. *)

val index : source:bool -> root:string -> Api_contract.operation list -> string
(** The index, ordered by path and then method. With [source] each row links to the
    [file:line] under [root] that declares its operation id; the committed copy leaves
    the column out, because a line number would churn on an unrelated edit. *)

(** The OpenAPI component schemas as a human-readable index, so a DTO field change is
    visible in a diff. *)

val components :
  title:string -> Api_contract.operation list -> (string * Yojson.Safe.t) list
(** The component schemas of the document built from the operations, by name. *)

val index : source:bool -> root:string -> (string * Yojson.Safe.t) list -> string
(** The index of the components. With [source] each one links to the [file:line] under
    [root] that declares it. *)

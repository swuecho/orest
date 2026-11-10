(** Where a name the contract carries is declared in the source.

    OCaml has no runtime reflection, so a tool that links a contract entry back to its
    declaration reads the source. Every such lookup has the same shape: a marker, such
    as the [~operation_id:] label, followed by the name in double quotes. This is the
    one scanner for it. *)

val declarations : root:string -> needles:string list -> string -> string
(** [declarations ~root ~needles] scans the [.ml] files under [root] once and returns a
    lookup from a name to the [file:line] of the first line where one of [needles] is
    immediately followed by that name and a closing double quote, or the empty string
    when there is none. A needle ends with the opening double quote. *)

val operation_ids : root:string -> string -> string
(** The declaration of each operation id: the [~operation_id] argument of its spec.
    Operation ids are unique, so this is a reliable reverse index of the contract. *)

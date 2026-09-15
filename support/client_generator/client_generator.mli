(** Generate an OCaml client module from an {!Api_contract.operation} list.

    The output is a thin, typed facade over {!Api_client}: one function per operation,
    with a labelled argument for every path, query, and header parameter and for the
    JSON body. Because the arguments come from the contract, a parameter that is added,
    renamed, made required, or removed becomes a compile error at the call site — the
    property that makes tapir-style description-driven clients useful.

    Payloads stay {!Yojson.Safe.t}: the contract carries JSON Schemas, not application
    types, so the generator does not invent OCaml types for them. Parameter types are
    inferred from the schema's JSON type ([integer], [boolean], or a string), and an
    array parameter becomes a list. *)

val generate : ?runtime_module:string -> Api_contract.operation list -> string
(** [generate operations] is the source of a client module for [operations]. The
    generated code calls [<runtime_module>.call_json] or [<runtime_module>.call_unit]
    (default [Api_client]); pass [~runtime_module] when the runtime is aliased.

    Raises [Invalid_argument] if two operation ids map to the same OCaml function name,
    which is how a real name collision (not merely a case difference) surfaces. *)

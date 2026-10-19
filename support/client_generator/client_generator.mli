(** Generate an OCaml client module from an {!Openapi.Api_contract.operation} list.

    The output is a thin, typed facade over {!Api_client}: one function per operation,
    with a labelled argument for every path, query, and header parameter and for the
    JSON body. Because the arguments come from the contract, a parameter that is added,
    renamed, made required, or removed becomes a compile error at the call site — the
    property that makes tapir-style description-driven clients useful.

    A JSON operation also takes [~decode], the application's own decoder for the success
    body ([My_dto.of_yojson]), so the function returns an application value rather than
    [Yojson.Safe.t]. An operation with a request body takes [~encode]
    ([My_dto.to_yojson]), and [~body] carries the application value, so one DTO types
    both directions. The contract carries JSON Schemas, not application types, so the
    generator does not invent OCaml types; pass {!Api_client.json_decoder} and
    [(fun json -> json)] to keep raw JSON. Parameter types are inferred from the
    schema's JSON type ([integer], [boolean], or a string), and an array parameter
    becomes a list. *)

val generate : ?runtime_module:string -> Api_contract.operation list -> string
(** [generate operations] is the source of a client module for [operations]. The
    generated code calls [<runtime_module>.call_json] or [<runtime_module>.call_unit]
    (default [Api_client]); pass [~runtime_module] when the runtime is aliased.

    Raises [Invalid_argument] if two operation ids map to the same OCaml function name,
    which is how a real name collision (not merely a case difference) surfaces. *)

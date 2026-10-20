(** Structural validation of a generated OpenAPI 3.1 document.

    The framework derives the contract from the endpoints, so the document is expected
    to be internally consistent. This module checks the properties that derivation alone
    does not prove and that consumers (the generated client, the documentation page)
    depend on: every [$ref] resolves, operation ids are unique, every operation answers
    with a documented success (a [2xx], or the [default] response of a handler-built
    answer), path parameters match their template, security schemes are defined, and
    every request body media type carries a schema. *)

val errors : Yojson.Safe.t -> string list
(** Every structural problem found, prefixed with the location that produced it. An
    empty list means the document passed. *)

val validate : Yojson.Safe.t -> unit
(** [validate document] raises [Failure] listing every structural problem, or returns
    [()] when the document is consistent. *)

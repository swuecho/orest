(** Every application operation's spec, for building the contract without wiring any
    service: the OpenAPI document, the generated indices, the mock server, and the
    contract check all read this list. The health probes are the framework's, in
    [Orest_web_runtime.Health.specs].

    The implementation is generated at build time from the [val <operation> : unit -> …]
    declarations of the [*_api.mli] files in this directory, in file-name order and then
    declaration order, so declaring a spec is what lists it. *)

val all : unit -> Spec.any list

(** Every application operation's spec, for building the contract without wiring any
    service: the OpenAPI document, the generated indices, the mock server, and the
    contract check all read this list. The health probes are the framework's, in
    [Orest_web_runtime.Health.specs]. *)

val all : unit -> Spec.any list

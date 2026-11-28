(** Liveness and readiness probes.

    [GET /health/live] answers [200 {"status":"up"}] while the process runs.
    [GET /health/ready] runs [readiness] and answers [200 {"status":"up"}] on success or
    [503 {"status":"down"}] on any failure, so probes need only the status code and the
    body stays machine-readable. *)

val specs : unit -> Spec.any list
(** The two probes' specs, for building the contract without a readiness check. *)

val endpoints : readiness:(unit -> unit App_effect.t) -> Endpoint.t list
(** {!specs}, implemented. *)

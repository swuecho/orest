(** The operation id recorded on a request by the compiled endpoint handler.

    {!Server.handler} installs the request telemetry before routing, and the endpoint
    handler records its operation id on the request, so a finished request can be
    reported as a span named by the contract operation rather than only by its path. *)

val set : Dream.request -> string -> unit
val current : Dream.request -> string option

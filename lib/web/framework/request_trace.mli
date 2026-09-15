(** The trace id of the current request.

    The request telemetry middleware records the id of the server span on the request,
    and returns it in the [X-Trace-Id] response header. {!current} lets a log line or
    application code read the same id, so a log, a response, and the trace in the
    backend can be correlated. *)

type context = { trace_id : string; span_id : string }

val trace_header : string
(** The response header carrying the trace id, ["X-Trace-Id"]. *)

val current : Dream.request -> context option
(** The current request's trace and span id, once the telemetry middleware has started
    the request span. *)

val set : Dream.request -> context -> unit
(** Records the context. Called by the telemetry middleware; exposed so a lower-level
    integration can seed it. *)

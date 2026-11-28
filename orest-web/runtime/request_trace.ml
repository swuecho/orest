(* The trace and span id of the request, set by the request telemetry middleware. It
   lets a log line and the response carry the same ids as the exported span, so an
   operator can move between a log, a response, and a trace. *)

type context = { trace_id : string; span_id : string }

let trace_header = "X-Trace-Id"
let field : context Http.Field.t = Http.Field.create ~name:"trace_context" ()
let set request context = Http.set_field request field context
let current request = Http.field request field

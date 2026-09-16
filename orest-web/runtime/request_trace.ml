(* The trace and span id of the request, set by the request telemetry middleware. It
   lets a log line and the response carry the same ids as the exported span, so an
   operator can move between a log, a response, and a trace. *)

type context = { trace_id : string; span_id : string }

let trace_header = "X-Trace-Id"

let field : context Dream.field =
  Dream.new_field ~name:"trace_context" ~show_value:(fun context -> context.trace_id) ()

let set request context = Dream.set_field request field context
let current request = Dream.field request field

(** The single-line request access log.

    {!Server.handler} installs this by default (in {!Text} or {!Json} format, configured
    by {!Server_settings.t.log_format}). In {!Text} format each request logs one aligned
    line to stderr with the time, status, duration, the request and trace ids, the
    method, and the target; the status is colored when stderr is a terminal. In {!Json}
    format each request logs one compact JSON object per line for log aggregators. *)

type format = Text | Json

val middleware : Http.middleware
(** Text-format access logging middleware. *)

val middleware_with : format:format -> Http.middleware
(** Access logging middleware in the requested {!type-format}. *)

val line :
  color:bool ->
  timestamp:string ->
  status:int ->
  duration_ms:float ->
  method_:string ->
  target:string ->
  request_id:string ->
  trace_id:string ->
  string
(** The formatted text line, exposed for tests and for a caller that wants the same
    format in a custom sink. *)

val json_line :
  timestamp:string ->
  status:int ->
  duration_ms:float ->
  method_:string ->
  target:string ->
  ?operation_id:string ->
  request_id:string ->
  trace_id:string ->
  unit ->
  string
(** A single-line JSON log entry carrying timestamp, status, duration_ms, method,
    target, optional operation_id, request_id, and trace_id. *)

(** The single-line request access log.

    {!Server.handler} installs this instead of Dream's default logger. Each request logs
    one aligned line to stderr with the time, status, duration, the request and trace
    ids, the method, and the target. The fixed-width parts come first and the
    variable-length target last, so the columns stay aligned; the status is colored when
    stderr is a terminal. *)

val middleware : Dream.middleware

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
(** The formatted line, exposed for tests and for a caller that wants the same format in
    a custom sink. *)

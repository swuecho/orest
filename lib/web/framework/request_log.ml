(* A request access log that carries the correlation ids. It replaces Dream's default
   logger so every line names the request id and the trace id, which lets an operator go
   from a log line to the trace in Grafana. The ids are recorded on the request by the
   middleware that wraps this one, so they are available after the response. *)

let middleware inner request =
  let started = Unix.gettimeofday () in
  let open Lwt.Syntax in
  let* response = inner request in
  let status = Dream.status response |> Dream.status_to_int in
  let duration_ms = (Unix.gettimeofday () -. started) *. 1000. in
  let request_id = Option.value (Request_id.current request) ~default:"-" in
  let trace_id =
    match Request_trace.current request with
    | Some context -> context.trace_id
    | None -> "-"
  in
  Dream.log "%s %s -> %d %.1fms request_id=%s trace_id=%s"
    (Dream.method_to_string (Dream.method_ request))
    (Dream.target request) status duration_ms request_id trace_id;
  Lwt.return response

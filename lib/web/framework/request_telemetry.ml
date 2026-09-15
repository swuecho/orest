(* One server span per request. The telemetry is installed for the whole handler, so a
   database or client call made inside it records against the same instance, and the span
   is installed as the trace context, so those calls become its children. The span is
   finished after the response is produced, including a response rendered by the deadline
   watchdog or the router fallbacks. *)

let outcome_of_status status =
  if status >= 500 then `Error (string_of_int status) else `Ok

(* The path without its query string, so the span name and [url.path] stay
   low-cardinality; the full target is not reported. *)
let path request =
  let target = Dream.target request in
  match String.index_opt target '?' with
  | Some index -> String.sub target 0 index
  | None -> target

let middleware ~telemetry inner request =
  App_telemetry.with_telemetry telemetry (fun () ->
      let method_ = Dream.method_to_string (Dream.method_ request) in
      let path = path request in
      let span =
        App_telemetry.start ~kind:App_telemetry.Server
          ~name:(method_ ^ " " ^ path)
          ~attributes:[ ("http.request.method", method_); ("url.path", path) ]
      in
      App_telemetry.with_span span (fun () ->
          let open Lwt.Syntax in
          let* response = inner request in
          let status = Dream.status response |> Dream.status_to_int in
          let operation_id = Endpoint_operation.current request in
          let attributes =
            [ ("http.response.status_code", string_of_int status) ]
            @
            match operation_id with
            | Some operation_id -> [ ("operation.id", operation_id) ]
            | None -> []
          in
          (* The operation id, known only after routing, gives the span its
             low-cardinality name; a request answered by the fallbacks keeps method and
             path. *)
          App_telemetry.finish ?name:operation_id
            { span with attributes = span.attributes @ attributes }
            (outcome_of_status status);
          Lwt.return response))

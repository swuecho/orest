(* One server span per request. The telemetry is installed for the whole handler, so a
   database or client call made inside it records against the same instance, and the span
   is installed as the trace context, so those calls become its children. The span is
   finished after the response is produced, including a response rendered by the deadline
   watchdog or the router fallbacks. *)

let outcome_of_status status =
  if status >= 500 then `Error (string_of_int status) else `Ok

(* The concrete path without its query string. It is only reported when no endpoint
   matched, so a 404 is debuggable; a matched request reports the route template. *)
let concrete_path request =
  let target = Dream.target request in
  match String.index_opt target '?' with
  | Some index -> String.sub target 0 index
  | None -> target

let middleware ~telemetry inner request =
  App_telemetry.with_telemetry telemetry (fun () ->
      let method_ = Dream.method_to_string (Dream.method_ request) in
      let concrete = concrete_path request in
      let incoming_trace =
        match Dream.header request "traceparent" with
        | Some value -> App_telemetry.parse_traceparent value
        | None -> None
      in
      let span =
        match incoming_trace with
        | Some (trace_id, parent_span_id) ->
            (* Continue the caller's trace so a distributed request is one trace. *)
            App_telemetry.start_with_parent ~trace_id ~parent_span_id
              ~kind:App_telemetry.Server
              ~name:(method_ ^ " " ^ concrete)
              ~attributes:[ ("http.request.method", method_) ]
        | None ->
            App_telemetry.start ~kind:App_telemetry.Server
              ~name:(method_ ^ " " ^ concrete)
              ~attributes:[ ("http.request.method", method_) ]
      in
      Request_trace.set request { trace_id = span.trace_id; span_id = span.span_id };
      App_telemetry.with_span span (fun () ->
          let finish_span ?status outcome =
            let operation = Endpoint_operation.current request in
            (* [http.route] is the low-cardinality route template; the concrete path is
               reported only when no endpoint matched, so a 404 is still debuggable. *)
            let route_attributes =
              match operation with
              | Some operation -> [ ("http.route", operation.route) ]
              | None -> [ ("url.path", concrete) ]
            in
            let operation_attributes =
              match operation with
              | Some operation -> [ ("operation.id", operation.operation_id) ]
              | None -> []
            in
            let request_attributes =
              match Request_id.current request with
              | Some request_id -> [ ("request.id", request_id) ]
              | None -> []
            in
            let status_attributes =
              match status with
              | Some status -> [ ("http.response.status_code", string_of_int status) ]
              | None -> []
            in
            let name =
              match operation with
              | Some operation -> operation.operation_id
              | None -> method_ ^ " " ^ concrete
            in
            App_telemetry.finish ~name
              {
                span with
                attributes =
                  span.attributes @ status_attributes @ route_attributes
                  @ operation_attributes @ request_attributes;
              }
              outcome
          in
          Lwt.try_bind
            (fun () -> inner request)
            (fun response ->
              let status = Dream.status response |> Dream.status_to_int in
              finish_span ~status (outcome_of_status status);
              Dream.set_header response Request_trace.trace_header span.trace_id;
              Lwt.return response)
            (fun exn ->
              let outcome =
                match exn with
                | Lwt.Canceled -> `Error "canceled"
                | exn -> `Error (Printexc.to_string exn)
              in
              finish_span outcome;
              Lwt.fail exn)))

(* OTLP/HTTP JSON export for [App_telemetry]. The protocol is a small, fixed JSON shape,
   so this needs no protobuf dependency: finished spans are queued and a background fiber
   POSTs them to the collector, reusing the HTTP transport the generated client uses. *)

let strip_trailing_slash url =
  let length = ref (String.length url) in
  while !length > 0 && url.[!length - 1] = '/' do
    decr length
  done;
  String.sub url 0 !length

(* OTLP span kind: 1 internal, 2 server, 3 client. A database call is a client span. *)
let kind_code = function
  | App_telemetry.Server -> 2
  | App_telemetry.Client -> 3
  | App_telemetry.Db -> 3

let status_json = function
  | `Ok -> `Assoc [ ("code", `Int 1) ]
  | `Error message -> `Assoc [ ("code", `Int 2); ("message", `String message) ]

let attribute (key, value) =
  `Assoc [ ("key", `String key); ("value", `Assoc [ ("stringValue", `String value) ]) ]

let nanos seconds = Printf.sprintf "%.0f" (seconds *. 1e9)

let span_json (span : App_telemetry.span) =
  `Assoc
    ([
       ("traceId", `String span.trace_id);
       ("spanId", `String span.span_id);
       ("name", `String span.name);
       ("kind", `Int (kind_code span.kind));
       ("startTimeUnixNano", `String (nanos span.start_time));
       ("endTimeUnixNano", `String (nanos (span.start_time +. span.duration)));
       ("attributes", `List (List.map attribute span.attributes));
       ("status", status_json span.outcome);
     ]
    @
    match span.parent_span_id with
    | Some parent -> [ ("parentSpanId", `String parent) ]
    | None -> [])

let payload ~service_name spans =
  `Assoc
    [
      ( "resourceSpans",
        `List
          [
            `Assoc
              [
                ( "resource",
                  `Assoc
                    [
                      ("attributes", `List [ attribute ("service.name", service_name) ]);
                    ] );
                ( "scopeSpans",
                  `List
                    [
                      `Assoc
                        [
                          ("scope", `Assoc [ ("name", `String "orest-web") ]);
                          ("spans", `List (List.map span_json spans));
                        ];
                    ] );
              ];
          ] );
    ]

let encode = payload

let exporter ?(endpoint = "http://localhost:4318") ?(service_name = "orest")
    ?(interval = 1.0) ?(transport = Api_client_unix.transport ()) () =
  let endpoint = strip_trailing_slash endpoint in
  let pending = Queue.create () in
  let stopped = ref false in
  let flush () =
    if Queue.is_empty pending then Lwt.return_unit
    else begin
      let spans = List.of_seq (Queue.to_seq pending) in
      Queue.clear pending;
      let body = Yojson.Safe.to_string (payload ~service_name spans) in
      let request : Api_client.request =
        {
          method_ = "POST";
          url = endpoint ^ "/v1/traces";
          headers = [ ("content-type", "application/json") ];
          body = Some body;
        }
      in
      let open Lwt.Syntax in
      let* result = transport request in
      (match result with
      | Ok response when response.Api_client.status >= 200 && response.status < 300 ->
          ()
      | Ok response ->
          Printf.eprintf "otel: export failed with status %d\n%!" response.status
      | Error message -> Printf.eprintf "otel: export failed: %s\n%!" message);
      Lwt.return_unit
    end
  in
  let rec loop () =
    if !stopped then Lwt.return_unit
    else
      let open Lwt.Syntax in
      let* () = Lwt_unix.sleep interval in
      let* () = Lwt.catch flush (fun _ -> Lwt.return_unit) in
      loop ()
  in
  Lwt.async loop;
  let telemetry = { App_telemetry.on_span = (fun span -> Queue.add span pending) } in
  let shutdown () =
    stopped := true;
    flush ()
  in
  (telemetry, shutdown)

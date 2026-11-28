(** Export {!App_kernel.App_telemetry} spans over OTLP/HTTP.

    {!exporter} is an {!App_kernel.App_telemetry.t} that batches finished spans and
    POSTs them as OTLP/HTTP JSON to an OpenTelemetry Collector. Point the collector at
    Tempo, Jaeger, or any other OTLP backend; the companion [observability/] directory
    in this repository is one such stack.

    The transport is HTTP only (it reuses {!Api_client_unix.transport}), which is what a
    sidecar or a same-network collector needs. A collector reached over TLS must be
    fronted by something that terminates it. *)

val exporter :
  ?endpoint:string ->
  ?service_name:string ->
  ?interval:float ->
  ?transport:Api_client.transport ->
  unit ->
  App_telemetry.t * (unit -> unit Lwt.t)
(** [exporter ?endpoint ?service_name ?interval ()] is the telemetry implementation and
    its shutdown.

    [endpoint] is the collector's OTLP/HTTP base URL, defaulting to
    [http://localhost:4318]; spans are sent to [endpoint ^ "/v1/traces"]. [service_name]
    is written as the OTLP resource attribute [service.name], defaulting to ["orest"]. A
    background fiber flushes at most once every [interval] seconds (default [1.0]).
    [transport] is the HTTP transport, defaulting to {!Api_client_unix.transport};
    injectable so a test can observe an export without a socket.

    Call the shutdown function once the server has stopped to flush the last batch; it
    also stops the background fiber. *)

val encode : service_name:string -> App_telemetry.span list -> Yojson.Safe.t
(** [encode ~service_name spans] is the OTLP/HTTP JSON body for [spans]. *)

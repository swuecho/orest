# Request deadlines and telemetry

Two pieces of the framework's runtime behavior: a per-request deadline that
bounds everything a handler does, and a telemetry seam that reports a span when
a request, a database call, or a client call finishes.

## Request deadlines

Set `REQUEST_TIMEOUT_SECONDS` (or `Server_settings.request_timeout_seconds`) to
give every request a deadline. `Server.handler` installs
`Request_deadline.middleware` inside CORS, the HEAD stripper, logging, and
correlation, and outside exception rendering, so a timeout response still
carries CORS headers, is logged, and has a request id.

The handler runs inside `App_effect.run_with_deadline`, which stores the
absolute deadline in the current Lwt fiber. Anything created while it is in
scope can read the remaining budget:

```ocaml
match Orest_web.App_effect.remaining () with
| None -> (* no deadline *) ...
| Some seconds -> ...
```

A database query does this automatically: `Postgres_database.execute` and
`with_transaction` wrap their work in `App_effect.within_deadline`, so a query
started after the budget is spent fails at once, and one that outlives it is
cancelled (the pool releases the connection). `within_deadline` is the identity
when no deadline is set, so there is no cost when the feature is off.

When the deadline passes, `Request_deadline` cancels the handler and answers
`503` with the standard error body. The cancellation unwinds through the usual
finalizers, so `Scoped_resource` releases and pooled connections are returned.

A service that makes its own outbound call can bound it the same way:

```ocaml
let result =
  Orest_web.App_effect.within_deadline
    (call_the_other_service ())
```

## Telemetry

`App_telemetry.t` is a single `on_span` callback:

```ocaml
type span = {
  name : string;                    (* "getEntry", "db entries.list", "client getEntry" *)
  kind : kind;                      (* Server | Client | Db *)
  attributes : (string * string) list;
  outcome : [ `Ok | `Error of string ];
  start_time : float;               (* Unix seconds *)
  duration : float;
  trace_id : string;                (* 32 hex characters *)
  span_id : string;                 (* 16 hex characters *)
  parent_span_id : string option;
}
```

Pass an implementation to `Server.run ~telemetry` (default
`App_telemetry.noop`). `App_telemetry.console` writes one line per span to
stderr for local development; an OpenTelemetry, Prometheus, or structured-log
adapter implements the same one function.

The framework records:

- **Server** — one span per request, named by the matched endpoint's operation
  id when a typed endpoint matched (a router fallback has none), with
  `http.request.method`, the route template as `http.route`, the response
  status, `operation.id`, and `request.id`. The concrete path is reported as
  `url.path` only when no endpoint matched, so a 404 is still debuggable while a
  matched request's attributes stay low-cardinality. Installed before routing, it
  is the ambient telemetry, so:
- **Db** — `Postgres_database.execute` reports one span per statement, with the
  SQL-declared operation name and `db.system = postgresql`.
- **Client** — `Api_client.call` reports one span per operation with the
  operation id and response status.

A span carries a trace id and a parent span id, so the server, database, and
client spans of one request form one trace. The same trace id is returned in the
`X-Trace-Id` response header and written to the access log next to the request
id; `Request_trace.current` exposes it to application code. A 4xx response is
`Ok` (the server did what the contract said); a 5xx is `Error`. The process
installs the adapter once at the composition root:

```ocaml
Server.run ~telemetry:App_telemetry.console ~title:"Registry API" settings endpoints
```

## Exporting spans over OTLP

`orest-web-otel` (`Otel_telemetry`) turns the seam into an OpenTelemetry export.
It batches finished spans and POSTs them as OTLP/HTTP JSON to a collector at
`<endpoint>/v1/traces`:

```ocaml
let telemetry, shutdown =
  Otel_telemetry.exporter ~endpoint:"http://otel-collector:4318"
    ~service_name:"orest-api" ()

Lwt.finalize
  (fun () -> Server.run ~telemetry ~title:"Registry API" settings endpoints)
  shutdown
```

`bin/main.ml` does exactly this, driven by `OTEL_EXPORTER_OTLP_ENDPOINT` and
`OTEL_SERVICE_NAME`, and calls the shutdown function after the socket is drained
so the last batch is not lost. With the endpoint unset, the exporter is not
built and telemetry stays the no-op.

Because a span carries a trace id and a parent span id, a trace backend groups
the spans of one request: the server span is named by the operation id, and the
database and client spans share its trace id and name it as their parent.

The trace also crosses services. An incoming W3C `traceparent` header continues
the caller's trace (the server span keeps the caller's trace id and names the
caller's span as its parent), and `Api_client.call` injects a `traceparent`
naming its client span, so a downstream service continues the same trace. Spans
the framework does not sample are exported, so the header carries the sampled
flag.

### Local stack

The documented development flow runs the API on the host (see
[setup](setup.md)); there is no API container image to build. The observability
stack runs in Compose alongside the database. `compose.yaml` keeps its `api` and
`migrate` services behind the `api` Compose profile, so bringing this stack up
does not build them.

- `otel-collector` — receives OTLP, forwards traces to Tempo, and derives
  request (RED) metrics from the spans;
- `tempo` — trace storage, queried by Grafana;
- `prometheus` — scrapes the span-derived metrics;
- `grafana` — the dashboard, with the Tempo and Prometheus datasources and an
  "Orest API" dashboard provisioned from `observability/`.

Start the stack, then run the API on the host pointed at the collector:

```sh
make observability-up
# Grafana:    http://localhost:3300  (anonymous admin)
# Tempo:      http://localhost:3200
# Prometheus: http://localhost:9090

# Starts the Compose database and the API watcher, exporting to the collector:
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318 make dev
```

The collector publishes OTLP on `localhost:4318`, which is why the host API uses
`http://localhost:4318` while the Compose `api` service (under `--profile api`)
uses the service name `http://otel-collector:4318`. `make observability-down`
stops the four observability services and leaves the database running.

Open Grafana, then **Explore → Tempo** to search traces (for example by
`service.name = orest-api`), or the **Orest API** dashboard for span rate,
requests by operation, p95 latency, and the 5xx ratio. The collector's config
lives in `observability/otel-collector.yaml`.

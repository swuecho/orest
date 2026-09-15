(** A minimal, dependency-free telemetry seam.

    The framework records one {!span} when a request, a database call, or a client call
    finishes. It does not depend on an observability library: a process installs a {!t}
    at the boundary (through the server's [~telemetry] argument, or {!with_telemetry} at
    a lower level) and an adapter maps spans to OpenTelemetry, metrics, or logs. {!noop}
    is the default, so telemetry costs nothing until it is wired.

    Spans carry a trace and span id. {!start} reads the current trace context, so a
    database or client call made while a server span is on the stack becomes its child;
    {!with_span} installs a span as that context. This is enough for a trace backend
    (Tempo, Jaeger) to group the spans of one request. *)

type kind = Server | Client | Db
type outcome = [ `Ok | `Error of string ]

type span = {
  name : string;
      (** A short, stable name, such as ["getEntry"] or ["db entries.list"]. *)
  kind : kind;
  attributes : (string * string) list;  (** Low-cardinality labels. *)
  outcome : outcome;
  start_time : float;  (** Unix seconds at which the span started. *)
  duration : float;  (** Seconds between the start and the end of the operation. *)
  trace_id : string;  (** 32 lowercase hex characters. *)
  span_id : string;  (** 16 lowercase hex characters. *)
  parent_span_id : string option;  (** The enclosing span, when there is one. *)
}

type t = { on_span : span -> unit }

val noop : t
(** Discards every span. *)

val current : unit -> t
(** The telemetry installed for the current Lwt fiber, or {!noop}. *)

val with_telemetry : t -> (unit -> 'a) -> 'a
(** [with_telemetry telemetry f] installs [telemetry] for [f ()] and restores the
    previous value afterwards. The server installs the request's telemetry this way so
    database and client calls inside the handler record against it. *)

val record : span -> unit
(** Reports a finished span to the current telemetry. *)

val start : kind:kind -> name:string -> attributes:(string * string) list -> span
(** [start ~kind ~name ~attributes] begins a span. Its trace id is the current trace's,
    and its parent is the current span, when one is installed; otherwise it starts a new
    trace. Finish it with {!finish}. *)

val start_with_parent :
  trace_id:string ->
  parent_span_id:string ->
  kind:kind ->
  name:string ->
  attributes:(string * string) list ->
  span
(** [start_with_parent] begins a span that continues a remote trace parsed from a
    [traceparent] header: it uses [trace_id] and names [parent_span_id] as its parent.
*)

val current_trace : unit -> (string * string) option
(** The [(trace_id, span_id)] of the span installed with {!with_span}, if any. Used to
    inject a [traceparent] header on an outgoing request. *)

val traceparent : trace_id:string -> parent_span_id:string -> string
(** The W3C [traceparent] header value for a trace and parent span. The sampled flag is
    set because this framework exports every span. *)

val parse_traceparent : string -> (string * string) option
(** [parse_traceparent value] is [(trace_id, parent_span_id)] for a valid version-0
    [traceparent], or [None]. Rejects malformed, zero, or version-[ff] values. *)

val with_span : span -> (unit -> 'a) -> 'a
(** [with_span span f] runs [f ()] with [span] as the current trace context, so spans
    started inside it become children of [span]. *)

val finish : ?name:string -> span -> outcome -> unit
(** [finish span outcome] sets the duration to the elapsed time and reports the span.
    [name] overrides the span's name, which lets a request span be named by the
    operation id that is only known after routing. *)

val console : t
(** Writes one line per span to stderr. Useful for local development and as a reference
    implementation. *)

val combine : t list -> t
(** Fans a span out to several implementations. *)

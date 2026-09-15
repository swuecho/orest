type kind = Server | Client | Db
type outcome = [ `Ok | `Error of string ]

type span = {
  name : string;
  kind : kind;
  attributes : (string * string) list;
  outcome : outcome;
  start_time : float;
  duration : float;
  trace_id : string;
  span_id : string;
  parent_span_id : string option;
}

type t = { on_span : span -> unit }

let noop = { on_span = (fun _ -> ()) }
let key : t Lwt.key = Lwt.new_key ()
let current () = Option.value (Lwt.get key) ~default:noop
let with_telemetry telemetry f = Lwt.with_value key (Some telemetry) f
let record span = (current ()).on_span span

(* The trace context installed by [with_span]: the span id children use as their parent,
   and the trace id they share. *)
type trace_context = { trace_id : string; span_id : string }

let trace_key : trace_context Lwt.key = Lwt.new_key ()
let random_state = lazy (Random.State.make_self_init ())

let random_hex bytes =
  let state = Lazy.force random_state in
  String.init (bytes * 2) (fun _ -> "0123456789abcdef".[Random.State.int state 16])

let start ~kind ~name ~attributes =
  let trace_id, parent_span_id =
    match Lwt.get trace_key with
    | Some context -> (context.trace_id, Some context.span_id)
    | None -> (random_hex 16, None)
  in
  {
    name;
    kind;
    attributes;
    outcome = `Ok;
    start_time = Unix.gettimeofday ();
    duration = 0.;
    trace_id;
    span_id = random_hex 8;
    parent_span_id;
  }

let with_span (span : span) f =
  Lwt.with_value trace_key (Some { trace_id = span.trace_id; span_id = span.span_id }) f

let finish ?name span outcome =
  let span = match name with Some name -> { span with name } | None -> span in
  record { span with outcome; duration = Unix.gettimeofday () -. span.start_time }

let kind_name = function Server -> "server" | Client -> "client" | Db -> "db"
let outcome_name = function `Ok -> "ok" | `Error message -> "error:" ^ message

let console =
  {
    on_span =
      (fun span ->
        Printf.eprintf "telemetry %s %s trace=%s span=%s outcome=%s duration=%.4fs\n%!"
          (kind_name span.kind) span.name
          (String.sub span.trace_id 0 8)
          span.span_id (outcome_name span.outcome) span.duration);
  }

let combine telemetries =
  { on_span = (fun span -> List.iter (fun t -> t.on_span span) telemetries) }

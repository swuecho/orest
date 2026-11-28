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

let make_span ~trace_id ~parent_span_id ~kind ~name ~attributes =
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

let start ~kind ~name ~attributes =
  match Lwt.get trace_key with
  | Some context ->
      make_span ~trace_id:context.trace_id ~parent_span_id:(Some context.span_id) ~kind
        ~name ~attributes
  | None ->
      make_span ~trace_id:(random_hex 16) ~parent_span_id:None ~kind ~name ~attributes

let start_with_parent ~trace_id ~parent_span_id ~kind ~name ~attributes =
  make_span ~trace_id ~parent_span_id:(Some parent_span_id) ~kind ~name ~attributes

let current_trace () =
  Option.map (fun context -> (context.trace_id, context.span_id)) (Lwt.get trace_key)

let traceparent ~trace_id ~parent_span_id =
  "00-" ^ trace_id ^ "-" ^ parent_span_id ^ "-01"

let is_lower_hex value =
  String.length value > 0
  && String.for_all
       (fun character ->
         (character >= '0' && character <= '9') || (character >= 'a' && character <= 'f'))
       value

let all_zero value = String.for_all (fun character -> character = '0') value

let parse_traceparent value =
  match String.split_on_char '-' value with
  | [ version; trace_id; parent_span_id; flags ]
    when String.equal version "00"
         && String.length trace_id = 32
         && String.length parent_span_id = 16
         && String.length flags = 2
         && is_lower_hex trace_id && is_lower_hex parent_span_id && is_lower_hex flags
         && (not (all_zero trace_id))
         && not (all_zero parent_span_id) ->
      Some (trace_id, parent_span_id)
  | _ -> None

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

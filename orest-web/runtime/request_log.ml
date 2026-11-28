(* Single-line access logs in human-readable text or structured JSON format. Writes to
   stderr so container runtimes and systemd journald capture every request. *)

type format = Text | Json

let color_enabled = lazy (Unix.isatty Unix.stderr)

let timestamp now =
  let tm = Unix.localtime now in
  let milliseconds = int_of_float (Float.rem now 1.0 *. 1000.) in
  Printf.sprintf "%02d:%02d:%02d.%03d" tm.tm_hour tm.tm_min tm.tm_sec milliseconds

let iso_timestamp now =
  match Ptime.of_float_s now with
  | Some p -> Ptime.to_rfc3339 ~frac_s:3 ~tz_offset_s:0 p
  | None -> timestamp now

(* Green for success, cyan for a redirect, yellow for a client error, red for a server
   error. Only used when stderr is a terminal. *)
let status_color status =
  if status >= 500 then "31"
  else if status >= 400 then "33"
  else if status >= 300 then "36"
  else "32"

let line ~color ~timestamp ~status ~duration_ms ~method_ ~target ~request_id ~trace_id =
  let status =
    if color then Printf.sprintf "\027[%sm%3d\027[0m" (status_color status) status
    else Printf.sprintf "%3d" status
  in
  (* The ids and the method are fixed-width, so they align; the target is last because
     its length varies. *)
  Printf.sprintf "%s  %s  %8.1fms  req=%s trace=%s  %-6s  %s" timestamp status
    duration_ms request_id trace_id method_ target

let json_line ~timestamp ~status ~duration_ms ~method_ ~target ?operation_id ~request_id
    ~trace_id () =
  let rounded_ms = Float.round (duration_ms *. 100.) /. 100. in
  let fields =
    [
      ("timestamp", `String timestamp);
      ("status", `Int status);
      ("duration_ms", `Float rounded_ms);
      ("method", `String method_);
      ("target", `String target);
    ]
    @ (match operation_id with
      | Some id -> [ ("operation_id", `String id) ]
      | None -> [])
    @ [ ("request_id", `String request_id); ("trace_id", `String trace_id) ]
  in
  Yojson.Safe.to_string (`Assoc fields)

let middleware_with ~format inner request =
  let started = Unix.gettimeofday () in
  let emit status =
    let duration_ms = (Unix.gettimeofday () -. started) *. 1000. in
    let request_id = Option.value (Request_id.current request) ~default:"-" in
    let trace_id =
      match Request_trace.current request with
      | Some context -> context.trace_id
      | None -> "-"
    in
    let method_ = Http.method_to_string (Http.meth request) in
    let target = Http.target request in
    let formatted =
      match format with
      | Text ->
          line ~color:(Lazy.force color_enabled) ~timestamp:(timestamp started) ~status
            ~duration_ms ~method_ ~target ~request_id ~trace_id
      | Json ->
          let operation_id =
            Option.map
              (fun (op : Endpoint_operation.operation) -> op.operation_id)
              (Endpoint_operation.current request)
          in
          json_line ~timestamp:(iso_timestamp started) ~status ~duration_ms ~method_
            ~target ?operation_id ~request_id ~trace_id ()
    in
    Printf.eprintf "%s\n%!" formatted
  in
  Lwt.try_bind
    (fun () -> inner request)
    (fun response ->
      emit (Http.status_to_int response.Http.status);
      Lwt.return response)
    (fun exn ->
      emit (match exn with Lwt.Canceled -> 499 | _ -> 500);
      Lwt.fail exn)

let middleware inner request = middleware_with ~format:Text inner request

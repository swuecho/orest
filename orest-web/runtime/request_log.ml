(* A single-line access log. Dream's own logger prefixes every line with fixed-width
   level and source columns, which leaves a wide gap and buries the request; this format
   leads with the timestamp and status, then the fixed-width correlation ids and method,
   and ends with the target, whose length varies. It writes to stderr at the same place
   Dream logs, but without Dream's column padding. *)

let color_enabled = lazy (Unix.isatty Unix.stderr)

let timestamp now =
  let tm = Unix.localtime now in
  let milliseconds = int_of_float (Float.rem now 1.0 *. 1000.) in
  Printf.sprintf "%02d:%02d:%02d.%03d" tm.tm_hour tm.tm_min tm.tm_sec milliseconds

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

let middleware inner request =
  let started = Unix.gettimeofday () in
  let emit status =
    let duration_ms = (Unix.gettimeofday () -. started) *. 1000. in
    let request_id = Option.value (Request_id.current request) ~default:"-" in
    let trace_id =
      match Request_trace.current request with
      | Some context -> context.trace_id
      | None -> "-"
    in
    Printf.eprintf "%s\n%!"
      (line ~color:(Lazy.force color_enabled) ~timestamp:(timestamp started) ~status
         ~duration_ms
         ~method_:(Dream.method_to_string (Dream.method_ request))
         ~target:(Dream.target request) ~request_id ~trace_id)
  in
  Lwt.try_bind
    (fun () -> inner request)
    (fun response ->
      emit (Dream.status response |> Dream.status_to_int);
      Lwt.return response)
    (fun exn ->
      emit (match exn with Lwt.Canceled -> 499 | _ -> 500);
      Lwt.fail exn)

(* A fixed-window rate limiter. One window per key, held in memory: the framework runs a
   single process, and a limiter exists to protect this process (login hashing, for
   example), not to be a distributed quota. A key that arrives after its window has
   elapsed starts a fresh window. *)

type t = {
  limit : int;
  window_seconds : float;
  table : (string, int * float) Hashtbl.t;
}

let create ~limit ~window_seconds () =
  if limit < 1 then invalid_arg "Rate_limit.create: limit must be at least 1";
  if window_seconds <= 0. then
    invalid_arg "Rate_limit.create: window_seconds must be positive";
  { limit; window_seconds; table = Hashtbl.create 64 }

(* [Dream.client] is [address:port]; the port changes on every connection, so a limiter
   keyed on it would never see a repeat. Strip it. An IPv6 address is bracketed. *)
let client_address request =
  let client = Dream.client request in
  match String.index_opt client '[' with
  | Some _ -> (
      match String.index_opt client ']' with
      | Some close -> String.sub client 0 (close + 1)
      | None -> client)
  | None -> (
      match String.rindex_opt client ':' with
      | Some index -> String.sub client 0 index
      | None -> client)

(* Drop keys whose window has elapsed. Called only when the table has grown large, so the
   sweep cost is amortized and the table cannot grow without bound. *)
let sweep t now =
  Hashtbl.filter_map_inplace
    (fun _ (count, start) ->
      if now -. start < t.window_seconds then Some (count, start) else None)
    t.table

let check ?(now = Unix.gettimeofday ()) t key =
  if Hashtbl.length t.table > 10_000 then sweep t now;
  match Hashtbl.find_opt t.table key with
  | Some (count, start) when now -. start < t.window_seconds ->
      if count < t.limit then (
        Hashtbl.replace t.table key (count + 1, start);
        Ok ())
      else
        Error (max 1 (int_of_float (Float.ceil (t.window_seconds -. (now -. start)))))
  | _ ->
      Hashtbl.replace t.table key (1, now);
      Ok ()

let middleware ?(policy = Error_policy.make ())
    ?(key = fun request -> Some (client_address request)) t inner request =
  match key request with
  | None -> inner request
  | Some key -> (
      match check t key with
      | Ok () -> inner request
      | Error retry_after ->
          let open Lwt.Syntax in
          let* response =
            Dream_adapter.respond_error policy request App_error.Too_many_requests
          in
          Dream.set_header response "Retry-After" (string_of_int retry_after);
          Lwt.return response)

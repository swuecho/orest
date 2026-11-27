(* A fixed-window rate limiter. One window per key, held in memory: the framework runs a
   single process, and a limiter exists to protect this process (login hashing, for
   example), not to be a distributed quota. A key that arrives after its window has
   elapsed starts a fresh window. *)

type t = {
  limit : int;
  window_seconds : float;
  table : (string, int * float) Hashtbl.t;
  mutable last_sweep : float;
}

let create ~limit ~window_seconds () =
  if limit < 1 then invalid_arg "Rate_limit.create: limit must be at least 1";
  if window_seconds <= 0. then
    invalid_arg "Rate_limit.create: window_seconds must be positive";
  { limit; window_seconds; table = Hashtbl.create 64; last_sweep = Float.neg_infinity }

(* [Dream.client] is [address:port]; the port changes on every connection, so a limiter
   keyed on it would never see a repeat. Strip it. An IPv6 address is bracketed; the
   brackets are dropped too, so the result has the form of an [X-Forwarded-For] entry. *)
let peer_address request =
  let client = Dream.client request in
  match (String.index_opt client '[', String.index_opt client ']') with
  | Some open_, Some close when open_ < close ->
      String.sub client (open_ + 1) (close - open_ - 1)
  | Some _, _ -> client
  | None, _ -> (
      match String.rindex_opt client ':' with
      | Some index -> String.sub client 0 index
      | None -> client)

let is_trusted trusted_proxies text =
  match Unix.inet_addr_of_string text with
  | address -> List.mem address trusted_proxies
  | exception Failure _ -> false

let forwarded_for request =
  Dream.headers request "X-Forwarded-For"
  |> List.concat_map (String.split_on_char ',')
  |> List.map String.trim
  |> List.filter (fun entry -> not (String.equal entry ""))

(* Each proxy appends the address it received the request from, so the chain is read from
   the nearest hop outward and stops at the first address that is not a trusted proxy:
   that is the last hop a trusted proxy vouched for. Entries farther out were supplied by
   the client and are never consulted. When every entry is trusted, the farthest one is
   the best available answer. *)
let client_address ?(trusted_proxies = []) request =
  let peer = peer_address request in
  if not (is_trusted trusted_proxies peer) then peer
  else
    let rec nearest_untrusted farthest_so_far = function
      | [] -> farthest_so_far
      | entry :: farther ->
          if is_trusted trusted_proxies entry then nearest_untrusted entry farther
          else entry
    in
    nearest_untrusted peer (List.rev (forwarded_for request))

(* Drop keys whose window has elapsed. Time-gated so a burst of more than 10,000 active
   keys within a single window cannot force an O(N) scan on every request. *)
let sweep t now =
  t.last_sweep <- now;
  Hashtbl.filter_map_inplace
    (fun _ (count, start) ->
      if now -. start < t.window_seconds then Some (count, start) else None)
    t.table

let check ?(now = Unix.gettimeofday ()) t key =
  if
    Hashtbl.length t.table > 10_000
    && now -. t.last_sweep >= Float.min t.window_seconds 60.
  then sweep t now;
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

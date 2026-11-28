type response = { status : int; headers : (string * string) list; body : string }
type outcome = Started | Replay of response | In_progress | Mismatch

type store = {
  start : key:string -> fingerprint:string -> outcome Lwt.t;
  finish : key:string -> response -> unit Lwt.t;
  abandon : key:string -> unit Lwt.t;
}

let header = "Idempotency-Key"
let max_key_length = 255

type entry = {
  fingerprint : string;
  started_at : float;
  seq : int;
  mutable answer : response option;
}

let memory ?(ttl = 86_400.) ?(max_entries = 10_000) () =
  if max_entries < 1 then
    invalid_arg "Idempotency.memory: max_entries must be at least 1";
  let entries : (string, entry) Hashtbl.t = Hashtbl.create 64 in
  let last_sweep = ref 0. in
  let next_seq = ref 0 in
  let sweep_now now =
    last_sweep := now;
    Hashtbl.filter_map_inplace
      (fun _ entry -> if now -. entry.started_at > ttl then None else Some entry)
      entries
  in
  (* Expired keys go in a sweep at most once a minute, so a busy server does not scan
     the table on every request. *)
  let sweep now = if now -. !last_sweep > 60. then sweep_now now in
  let evict_oldest () =
    let oldest = ref None in
    Hashtbl.iter
      (fun key entry ->
        match !oldest with
        | Some (_, ts, seq)
          when entry.started_at > ts
               || (Float.equal entry.started_at ts && entry.seq >= seq) ->
            ()
        | _ -> oldest := Some (key, entry.started_at, entry.seq))
      entries;
    Option.iter (fun (key, _, _) -> Hashtbl.remove entries key) !oldest
  in
  let start ~key ~fingerprint =
    let now = Unix.gettimeofday () in
    sweep now;
    let outcome =
      match Hashtbl.find_opt entries key with
      | Some entry when now -. entry.started_at <= ttl -> (
          if not (String.equal entry.fingerprint fingerprint) then Mismatch
          else
            match entry.answer with Some answer -> Replay answer | None -> In_progress)
      | _ ->
          if Hashtbl.length entries >= max_entries then (
            sweep_now now;
            if Hashtbl.length entries >= max_entries then evict_oldest ());
          let seq = !next_seq in
          incr next_seq;
          Hashtbl.replace entries key
            { fingerprint; started_at = now; seq; answer = None };
          Started
    in
    Lwt.return outcome
  in
  let finish ~key answer =
    (match Hashtbl.find_opt entries key with
    | Some entry when Option.is_none entry.answer -> entry.answer <- Some answer
    | Some _ | None -> ());
    Lwt.return_unit
  in
  let abandon ~key =
    Hashtbl.remove entries key;
    Lwt.return_unit
  in
  { start; finish; abandon }

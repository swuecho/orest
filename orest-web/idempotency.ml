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
  mutable answer : response option;
}

let memory ?(ttl = 86_400.) () =
  let entries : (string, entry) Hashtbl.t = Hashtbl.create 64 in
  let last_sweep = ref 0. in
  (* Expired keys go in a sweep at most once a minute, so a busy server does not scan
     the table on every request. *)
  let sweep now =
    if now -. !last_sweep > 60. then (
      last_sweep := now;
      Hashtbl.filter_map_inplace
        (fun _ entry -> if now -. entry.started_at > ttl then None else Some entry)
        entries)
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
          Hashtbl.replace entries key { fingerprint; started_at = now; answer = None };
          Started
    in
    Lwt.return outcome
  in
  let finish ~key answer =
    (match Hashtbl.find_opt entries key with
    | Some entry -> entry.answer <- Some answer
    | None -> ());
    Lwt.return_unit
  in
  let abandon ~key =
    Hashtbl.remove entries key;
    Lwt.return_unit
  in
  { start; finish; abandon }

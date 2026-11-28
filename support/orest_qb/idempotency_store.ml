module Idempotency = Orest_web.Idempotency

let create_table_sql =
  {sql|CREATE TABLE orest_idempotency_keys (
  key TEXT PRIMARY KEY,
  fingerprint TEXT NOT NULL,
  status INTEGER,
  headers TEXT,
  body TEXT,
  started_at TIMESTAMPTZ NOT NULL DEFAULT now()
)|sql}

exception Store_failed of string

let expire ~ttl ~key =
  Qb.Stmt.make ~name:"idempotency.expire"
    "DELETE FROM orest_idempotency_keys WHERE key = $1 AND started_at < now() - \
     make_interval(secs => $2)"
    Qb.Stmt.[ arg Qb.text key; arg Qb.float ttl ]
    Qb.Stmt.unit

let claim ~key ~fingerprint =
  Qb.Stmt.make ~name:"idempotency.claim"
    "INSERT INTO orest_idempotency_keys (key, fingerprint) VALUES ($1, $2) ON CONFLICT \
     (key) DO NOTHING RETURNING key"
    Qb.Stmt.[ arg Qb.text key; arg Qb.text fingerprint ]
    (Qb.Stmt.ret Qb.text)

let held ~key =
  Qb.Stmt.make ~name:"idempotency.held"
    "SELECT fingerprint, status, headers, body FROM orest_idempotency_keys WHERE key = \
     $1"
    Qb.Stmt.[ arg Qb.text key ]
    Qb.Stmt.(
      let+ fingerprint = ret Qb.text
      and+ status = ret (Qb.nullable Qb.int)
      and+ headers = ret (Qb.nullable Qb.text)
      and+ body = ret (Qb.nullable Qb.text) in
      (fingerprint, status, headers, body))

let record ~key (answer : Idempotency.response) =
  let headers =
    Yojson.Safe.to_string
      (`List (List.map (fun (n, v) -> `List [ `String n; `String v ]) answer.headers))
  in
  Qb.Stmt.make ~name:"idempotency.finish"
    "UPDATE orest_idempotency_keys SET status = $2, headers = $3, body = $4 WHERE key \
     = $1"
    Qb.Stmt.
      [
        arg Qb.text key;
        arg Qb.int answer.status;
        arg Qb.text headers;
        arg Qb.text answer.body;
      ]
    Qb.Stmt.unit

let release ~key =
  Qb.Stmt.make ~name:"idempotency.abandon"
    "DELETE FROM orest_idempotency_keys WHERE key = $1"
    Qb.Stmt.[ arg Qb.text key ]
    Qb.Stmt.unit

let decode_headers text =
  match Yojson.Safe.from_string text with
  | `List pairs ->
      List.filter_map
        (function `List [ `String n; `String v ] -> Some (n, v) | _ -> None)
        pairs
  | _ | (exception Yojson.Json_error _) -> []

(* The store's functions return plain promises; a database failure becomes an
   exception, which the endpoint's guard answers as an unexpected failure. *)
let run database ~operation f =
  let open Lwt.Syntax in
  let+ result = Database.run ~operation database f in
  match result with
  | Ok value -> value
  | Error error -> raise (Store_failed (Orest_web.Error_policy.error_message error))

let create ?(ttl = 86_400.) database : Idempotency.store =
  let start ~key ~fingerprint =
    run database ~operation:"idempotency.start" (fun db ->
        let open Lwt_result.Syntax in
        let* () = Qb_lwt.execute db (expire ~ttl ~key) in
        let* claimed = Qb_lwt.fetch_opt db (claim ~key ~fingerprint) in
        match claimed with
        | Some _ -> Lwt_result.return Idempotency.Started
        | None -> (
            let+ row = Qb_lwt.fetch_opt db (held ~key) in
            match row with
            (* Released between the two statements: as if still running. *)
            | None -> Idempotency.In_progress
            | Some (held, _, _, _) when not (String.equal held fingerprint) ->
                Idempotency.Mismatch
            | Some (_, Some status, headers, body) ->
                Idempotency.Replay
                  {
                    status;
                    headers = Option.fold ~none:[] ~some:decode_headers headers;
                    body = Option.value body ~default:"";
                  }
            | Some (_, None, _, _) -> Idempotency.In_progress))
  in
  let finish ~key answer =
    run database ~operation:"idempotency.finish" (fun db ->
        Qb_lwt.execute db (record ~key answer))
  in
  let abandon ~key =
    App_effect.run_with_deadline
      (Unix.gettimeofday () +. 5.0)
      (fun () ->
        run database ~operation:"idempotency.abandon" (fun db ->
            Qb_lwt.execute db (release ~key)))
  in
  { start; finish; abandon }

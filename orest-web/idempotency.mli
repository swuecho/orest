(** Idempotency keys: a client retries a [POST] or [PATCH] without doing it twice.

    A client sends [Idempotency-Key: <unique value>] with a request it may retry. The
    first request with a key runs and its response is stored; a later request with the
    same key and the same content gets the stored response back, with
    [Idempotent-Replayed: true], instead of running again. Reusing a key for a different
    request is a [422]; retrying while the first is still running is a [409]. Keys are
    kept per credential (the [Authorization] and [Cookie] headers), so one client cannot
    replay another's response.

    An operation opts in with [~idempotent:true] on {!Spec.post} or {!Spec.patch}, which
    documents the header. A response is stored only when the request was handled: a
    [5xx] is not, so a retry after a server failure runs again. The server keeps the
    store: {!memory} by default, or a shared one for several instances (the
    [orest-web-qb] package has a PostgreSQL store). *)

type response = { status : int; headers : (string * string) list; body : string }
(** A response as stored and replayed. *)

type outcome =
  | Started  (** No request had this key: this one runs, and must finish or abandon. *)
  | Replay of response  (** A request with this key and content was answered. *)
  | In_progress  (** A request with this key is still running. *)
  | Mismatch  (** This key was used for a request with other content. *)

type store = {
  start : key:string -> fingerprint:string -> outcome Lwt.t;
      (** Atomically claims [key] for a request whose content hashes to [fingerprint],
          or reports what the key already holds. *)
  finish : key:string -> response -> unit Lwt.t;
      (** Records the response of a request that {!start} let run. *)
  abandon : key:string -> unit Lwt.t;
      (** Releases a key whose request failed, so a retry runs again. *)
}

val memory : ?ttl:float -> ?max_entries:int -> unit -> store
(** A store in this process, for one server instance. A key is kept for [ttl] seconds
    (default 24 hours) after its request started, up to [max_entries] (default 10,000);
    when full, expired keys are swept and the oldest remaining entry is evicted. *)

val header : string
(** ["Idempotency-Key"]. *)

val max_key_length : int
(** 255: a longer key is a [422]. *)

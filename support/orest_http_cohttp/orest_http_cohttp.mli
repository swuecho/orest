(** Standalone HTTP/1.1 server backend over [cohttp-lwt-unix].

    Isolates the wire server behind a single {!serve} entry point with plain OCaml
    request/response records and no dependency on [orest-web]. Supports explicit
    interface binding, optional [SO_REUSEPORT] for multi-process scaling on Linux,
    pull-stream request bodies, flushed chunked/SSE response streaming, and graceful
    listener shutdown. *)

type body = { read : unit -> string option Lwt.t; close : unit -> unit Lwt.t }
type stream = (string -> unit Lwt.t) -> unit Lwt.t

type request = {
  meth : string;
  target : string;
  client : string option;
  headers : (string * string) list;
  query : (string * string) list;
  body : body;
}

type response = {
  status : int;
  headers : (string * string) list;
  body : string;
  stream : stream option;
}

val serve :
  ?reuse_port:bool ->
  ?backlog:int ->
  ?on_listen:(int -> unit) ->
  interface:string ->
  port:int ->
  stop:unit Lwt.t ->
  (request -> response Lwt.t) ->
  unit Lwt.t
(** Binds a TCP socket on [interface:port] and serves [handler] until [stop] resolves.
    When [reuse_port] is [true] (default [false]), sets [Unix.SO_REUSEPORT] before
    binding so multiple OS processes can share the same address and port. [on_listen] is
    called once the socket is bound and listening, with the actual bound port (useful
    when [port = 0] in tests). *)
